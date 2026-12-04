import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart';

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
const _deptColors = [Color(0xFF5B7CFA), Color(0xFF2FB6A3), Color(0xFFE0884F), Color(0xFFB67AE8), Color(0xFFD9607A), Color(0xFF6AA84F), Color(0xFFC9A227), Color(0xFF4AA3D9), Color(0xFFE25555), Color(0xFF7C8594)];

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
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (st) { 'doing' => n.acc, 'done' => n.good, 'paused' => dark ? const Color(0xFFF5B84A) : const Color(0xFFA35F00), _ => n.mut };
}

Color _warn(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? const Color(0xFFF5B84A) : const Color(0xFFA35F00);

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
    if (e != null && !e.canEdit) {
      await showDialog<void>(context: context, builder: (_) => _EventView(s, e));
      return;
    }
    final msg = await showDialog<String>(context: context, builder: (_) => EventForm(s, event: e, day: day));
    if (msg != null && mounted) {
      _toast(context, msg);
      _load();
    }
  }

  Future<void> _openPlan(CalPlan? p) async {
    final msg = await showDialog<String>(context: context, builder: (_) => PlanForm(s, plan: p));
    if (msg != null && mounted) {
      _toast(context, msg);
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return LayoutBuilder(builder: (context, c) {
      final narrow = c.maxWidth < 640;
      final header = Padding(
        padding: EdgeInsets.fromLTRB(narrow ? 12 : 20, 16, narrow ? 12 : 20, 8),
        child: Wrap(spacing: 12, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: c.maxWidth - 40),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              const Text('Lịch và kế hoạch', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              Text('Lịch họp, sự kiện, hạn chót và kế hoạch của công ty, phòng ban', style: TextStyle(color: n.mut, fontSize: 13)),
            ]),
          ),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'month', icon: Icon(Icons.calendar_month_outlined, size: 18), label: Text('Lịch tháng')),
              ButtonSegment(value: 'plans', icon: Icon(Icons.track_changes, size: 18), label: Text('Kế hoạch')),
            ],
            selected: {_tab},
            onSelectionChanged: (v) => setState(() => _tab = v.first),
          ),
        ]),
      );
      final depts = s.departments.where((d) => d['visible'] == true).toList();
      final filterVal = _filter == 'all' || _filter == 'co' || depts.any((d) => '${d['id']}' == _filter) ? _filter : 'all';
      final bar = Padding(
        padding: EdgeInsets.fromLTRB(narrow ? 12 : 20, 4, narrow ? 12 : 20, 12),
        child: Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: narrow ? c.maxWidth - 24 : 280),
            child: DropdownButtonFormField<String>(
              initialValue: filterVal,
              isExpanded: true,
              decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10)),
              items: [
                const DropdownMenuItem(value: 'all', child: Text('Tất cả lịch tôi xem được', overflow: TextOverflow.ellipsis)),
                const DropdownMenuItem(value: 'co', child: Text('Toàn công ty')),
                for (final d in depts) DropdownMenuItem(value: '${d['id']}', child: Text(d['name'] as String? ?? '', overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() => _filter = v ?? 'all'),
            ),
          ),
          if (_tab == 'month')
            Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(tooltip: 'Tháng trước', onPressed: () => _nav(-1), icon: const Icon(Icons.chevron_left)),
              SizedBox(width: 118, child: Text('Tháng ${_month.month}, ${_month.year}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800))),
              IconButton(tooltip: 'Tháng sau', onPressed: () => _nav(1), icon: const Icon(Icons.chevron_right)),
              const SizedBox(width: 4),
              OutlinedButton(onPressed: () => _nav(0), child: const Text('Hôm nay')),
            ]),
          if (_canCreate && _events != null)
            _tab == 'month'
                ? FilledButton.icon(onPressed: () => _openEvent(null), icon: const Icon(Icons.add), label: const Text('Thêm lịch'))
                : FilledButton.icon(onPressed: () => _openPlan(null), icon: const Icon(Icons.add), label: const Text('Thêm kế hoạch')),
        ]),
      );
      final Widget body;
      if (_err != null && _events == null) {
        body = Padding(padding: const EdgeInsets.all(24), child: Text(_err!, style: TextStyle(color: n.bad)));
      } else if (_events == null) {
        body = Padding(padding: const EdgeInsets.all(24), child: Text('Đang tải lịch…', style: TextStyle(color: n.mut)));
      } else if (_tab == 'plans') {
        body = _PlansView(s, _plans.where((p) => _in(p.deptId)).toList(), canCreate: _canCreate, width: c.maxWidth, onOpen: _openPlan);
      } else {
        body = _monthView(context, c.maxWidth, narrow);
      }
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.only(bottom: 20), children: [header, bar, body]),
      );
    });
  }

  Widget _monthView(BuildContext context, double width, bool narrow) {
    final n = context.neo;
    final evs = _events!.where((e) => _in(e.deptId)).toList();
    final plans = _plans.where((p) => _in(p.deptId)).toList();
    final today = dayOnly(DateTime.now());
    final offset = (DateTime(_month.year, _month.month, 1).weekday + 6) % 7;
    final cellH = narrow ? 70.0 : 108.0;
    Widget cell(int i) {
      final day = DateTime(_month.year, _month.month, 1 - offset + i);
      final list = evs.where((e) => e.on(day)).toList();
      final due = plans.where((p) => dayOnly(p.due) == day && p.status != 'done').toList();
      final items = <Widget>[
        for (final e in list) _EvChip(e.title, e.color, time: e.allDay ? null : hhmm(e.start), small: narrow, tip: '${e.title} · ${e.time}', onTap: () => _openEvent(e)),
        for (final p in due) _EvChip(p.title, p.late ? _planRed : _planGreen, plan: true, small: narrow, tip: 'Hạn: ${p.title}', onTap: () => _openPlan(p)),
      ];
      final out = day.month != _month.month, isToday = day == today, sel = _sel == day, wkend = i % 7 >= 5;
      final bg = wkend ? Color.lerp(n.card, n.card2, .5)! : n.card;
      return Expanded(
        child: Material(
          color: bg,
          child: InkWell(
            onTap: () => setState(() => _sel = day),
            hoverColor: n.acc.withValues(alpha: .06),
            child: Container(
              constraints: BoxConstraints(minHeight: cellH),
              decoration: sel ? BoxDecoration(border: Border.all(color: n.acc, width: 2)) : null,
              padding: EdgeInsets.all(narrow ? 3 : 6),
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
                      child: Text('${day.day}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: isToday ? Colors.white : null)),
                    ),
                  ),
                  ...items.take(3),
                  if (items.length > 3) Text('+${items.length - 3} nữa', maxLines: 1, overflow: TextOverflow.clip, style: TextStyle(fontSize: narrow ? 10 : 11, color: n.mut, fontWeight: FontWeight.w600)),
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
          for (var i = 0; i < 7; i++)
            Expanded(
              child: Container(
                color: n.side,
                padding: const EdgeInsets.symmetric(vertical: 8),
                margin: EdgeInsets.only(right: i < 6 ? 1 : 0),
                child: Text(_wd[i], textAlign: TextAlign.center, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: i >= 5 ? n.acct : n.mut)),
              ),
            ),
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
    final side = Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: n.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: n.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (selList != null) ...[
          Text('${_wdLong[_sel!.weekday - 1]}, ${_p2(_sel!.day)}/${_p2(_sel!.month)}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          if (selList.isEmpty) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text('Không có lịch.', style: TextStyle(color: n.mut))),
          for (final e in selList) _EvCard(s, e, onTap: () => _openEvent(e)),
          if (_canCreate) OutlinedButton.icon(onPressed: () => _openEvent(null, day: _sel), icon: const Icon(Icons.add), label: const Text('Thêm lịch ngày này')),
          Divider(height: 28, color: n.line),
        ],
        const Text('Sắp diễn ra', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        if (upcoming.isEmpty) Text('Chưa có lịch sắp tới.', style: TextStyle(color: n.mut)),
        for (final e in upcoming) _EvCard(s, e, onTap: () => _openEvent(e)),
        const SizedBox(height: 12),
        Wrap(spacing: 12, runSpacing: 6, children: [
          for (final k in eventKinds.values) _Legend(k.$1, k.$2),
          const _Legend('Hạn kế hoạch', _planGreen),
        ]),
      ]),
    );
    final pad = EdgeInsets.symmetric(horizontal: narrow ? 8 : 20);
    if (width >= 1100) {
      return Padding(
        padding: pad,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: grid), const SizedBox(width: 18), SizedBox(width: 300, child: side)]),
      );
    }
    return Padding(padding: pad, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [grid, const SizedBox(height: 18), side]));
  }
}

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
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: small ? 3 : 6, vertical: 2),
              child: Row(children: [
                if (plan)
                  Icon(Icons.flag_outlined, size: 11, color: color)
                else
                  Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                SizedBox(width: small ? 2 : 4),
                if (time != null && !small) ...[Text(time!, style: TextStyle(fontSize: fs, color: n.mut)), const SizedBox(width: 4)],
                Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, softWrap: false, style: TextStyle(fontSize: fs, fontWeight: FontWeight.w600, color: plan ? color : n.tx))),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _EvCard extends StatelessWidget {
  const _EvCard(this.s, this.e, {required this.onTap});
  final Store s;
  final CalEvent e;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final k = e.color;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: n.card2,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border(left: BorderSide(color: k, width: 3))),
            padding: const EdgeInsets.all(8),
            child: Row(children: [
              Container(
                width: 40,
                padding: const EdgeInsets.symmetric(vertical: 4),
                decoration: BoxDecoration(color: Color.lerp(n.card, k, .16), borderRadius: BorderRadius.circular(8)),
                child: Column(children: [
                  Text('${e.start.day}', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: k, height: 1.1)),
                  Text('Th${e.start.month}', style: TextStyle(fontSize: 10, color: n.mut, fontWeight: FontWeight.w700)),
                ]),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                  Text('${eventKinds[e.kind]!.$1} · ${e.time} · ${deptName(s, e.deptId)}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: n.mut)),
                  if (e.location.isNotEmpty)
                    Row(children: [
                      Icon(Icons.place_outlined, size: 12, color: n.mut),
                      const SizedBox(width: 3),
                      Expanded(child: Text(e.location, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: n.mut))),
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

class _Tag extends StatelessWidget {
  const _Tag(this.text, this.color);
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
        decoration: BoxDecoration(color: color.withValues(alpha: .14), borderRadius: BorderRadius.circular(7)),
        child: Text(text, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
      );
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

/// Trang Kế hoạch: thống kê, nhóm theo phòng ban, thanh tiến độ và dòng thời gian (2 tuần trước → 11 tuần sau).
class _PlansView extends StatelessWidget {
  const _PlansView(this.s, this.plans, {required this.canCreate, required this.width, required this.onOpen});
  final Store s;
  final List<CalPlan> plans;
  final bool canCreate;
  final double width;
  final void Function(CalPlan) onOpen;

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final narrow = width < 640, wide = width >= 900;
    final now = DateTime.now(), today = dayOnly(now);
    final late = plans.where((p) => p.late).length, doing = plans.where((p) => p.status == 'doing').length;
    final soon = plans.where((p) => p.status != 'done' && !p.late && daysLeft(p.due) <= 7).length, done = plans.where((p) => p.status == 'done').length;
    final w0 = today.subtract(const Duration(days: 14)), w1 = today.add(const Duration(days: 76));
    double pct(DateTime t) => (t.difference(w0).inMilliseconds / w1.difference(w0).inMilliseconds).clamp(0.0, 1.0);
    final groups = plans.map((p) => p.deptId).toSet().toList()..sort((a, b) => a == null ? -1 : (b == null ? 1 : a.compareTo(b)));
    final stats = [(doing, 'Đang làm', n.acc), (soon, 'Đến hạn trong 7 ngày', _warn(context)), (late, 'Quá hạn', n.bad), (done, 'Hoàn thành', n.good)];
    Widget stat((int, String, Color) x) => Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: n.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: n.line)),
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(width: 4, color: x.$3),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${x.$1}', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: x.$3)),
                    Text(x.$2, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: n.mut)),
                  ]),
                ),
              ),
            ]),
          ),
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
              Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(color: n.card2.withValues(alpha: .5), borderRadius: BorderRadius.circular(6)))),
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
              Positioned(left: b.maxWidth * pct(now) - 1, top: 0, bottom: 0, width: 2, child: ColoredBox(color: n.acc)),
            ]);
          }),
        );

    Widget row(CalPlan p) {
      final owner = p.ownerId == null ? null : s.userById(p.ownerId!);
      final sc = _statusColor(context, p.status);
      final c = p.late ? n.bad : sc;
      final left = daysLeft(p.due);
      final main = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: p.late ? n.bad : null)),
        const SizedBox(height: 5),
        Wrap(spacing: 4, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          _Tag(planStatus[p.status]!, sc),
          if (owner != null) ...[const SizedBox(width: 2), Avatar(s, owner, size: 18), Text(owner.name, style: TextStyle(fontSize: 12, color: n.mut))],
          Text('· hạn ${fmtDate(p.due)}', style: TextStyle(fontSize: 12, color: n.mut)),
          if (p.late)
            Text('· quá hạn ${-left} ngày', style: TextStyle(fontSize: 12, color: n.bad, fontWeight: FontWeight.w700))
          else if (p.status != 'done')
            Text('· còn $left ngày', style: TextStyle(fontSize: 12, color: n.mut)),
        ]),
        const SizedBox(height: 5),
        _Bar(p.progress, c),
      ]);
      return InkWell(
        onTap: () => onOpen(p),
        child: Container(
          decoration: BoxDecoration(border: Border(top: BorderSide(color: n.line))),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: LayoutBuilder(builder: (context, b) => Row(children: [
                Expanded(child: main),
                const SizedBox(width: 12),
                SizedBox(width: wide ? 48 : 44, child: Text('${p.progress}%', textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w800, fontFeatures: [FontFeature.tabularFigures()]))),
                if (wide) ...[const SizedBox(width: 12), SizedBox(width: b.maxWidth * .38, child: timeline(p, c))],
              ])),
        ),
      );
    }

    Widget groupHead(int? g) {
      if (g == null) return Icon(Icons.apartment, size: 20, color: n.mut);
      final d = s.departments.where((x) => x['id'] == g).firstOrNull ?? {};
      final name = (d['name'] as String? ?? '?').trim();
      final hex = d['color'] as String?;
      final col = hex != null && RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(hex) ? Color(int.parse('FF${hex.substring(1)}', radix: 16)) : _deptColors[g % _deptColors.length];
      return Container(
        width: 22,
        height: 22,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: col, borderRadius: BorderRadius.circular(6)),
        child: Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
      );
    }

    final pad = EdgeInsets.symmetric(horizontal: narrow ? 8 : 20);
    return Padding(
      padding: pad,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        statGrid,
        const SizedBox(height: 16),
        if (plans.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
            child: Column(children: [
              Icon(Icons.event_available_outlined, size: 72, color: n.acc.withValues(alpha: .6)),
              const SizedBox(height: 12),
              const Text('Chưa có kế hoạch nào', style: TextStyle(fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text(
                canCreate ? 'Bấm "Thêm kế hoạch" để giao việc có hạn hoàn thành cho phòng ban.' : 'Trưởng phòng, phó phòng hoặc trưởng nhóm sẽ tạo kế hoạch cho phòng.',
                textAlign: TextAlign.center,
                style: TextStyle(color: n.mut),
              ),
            ]),
          ),
        for (final g in groups)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 4),
            decoration: BoxDecoration(color: n.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: n.line)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(children: [groupHead(g), const SizedBox(width: 8), Expanded(child: Text(deptName(s, g), overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)))]),
              ),
              if (wide)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
                  child: LayoutBuilder(builder: (context, b) => Row(children: [const Spacer(), SizedBox(width: b.maxWidth * .38, child: scale())])),
                ),
              for (final p in plans.where((p) => p.deptId == g)) row(p),
            ]),
          ),
      ]),
    );
  }
}

/// Xem lịch (người không có quyền sửa).
class _EventView extends StatelessWidget {
  const _EventView(this.s, this.e);
  final Store s;
  final CalEvent e;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    Widget line(IconData i, String t) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(i, size: 16, color: n.mut), const SizedBox(width: 8), Expanded(child: SelectableText(t))]),
        );
    return AlertDialog(
      title: Row(children: [
        Expanded(child: Text(e.title)),
        IconButton(tooltip: 'Đóng', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
      ]),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            _Tag(eventKinds[e.kind]!.$1, e.color),
            line(Icons.schedule, '${_wdLong[e.start.weekday - 1]}, ${fmtDate(e.start)} · ${e.time}'),
            if (e.location.isNotEmpty) line(Icons.place_outlined, e.location),
            line(Icons.groups_outlined, deptName(s, e.deptId)),
            if (e.description.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.all(12),
                width: double.infinity,
                decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(10), border: Border(left: BorderSide(color: e.color, width: 3))),
                child: SelectableText(e.description, style: const TextStyle(height: 1.45)),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Nút xoá bấm hai lần (giống web: "Bấm lần nữa để xoá").
class _DeleteButton extends StatefulWidget {
  const _DeleteButton(this.onConfirm, {required this.enabled});
  final Future<void> Function() onConfirm;
  final bool enabled;
  @override
  State<_DeleteButton> createState() => _DeleteButtonState();
}

class _DeleteButtonState extends State<_DeleteButton> {
  bool _armed = false;
  @override
  Widget build(BuildContext context) => TextButton.icon(
        style: TextButton.styleFrom(foregroundColor: context.neo.bad),
        onPressed: !widget.enabled ? null : () => _armed ? widget.onConfirm() : setState(() => _armed = true),
        icon: const Icon(Icons.delete_outline, size: 18),
        label: Text(_armed ? 'Bấm lần nữa để xoá' : 'Xoá'),
      );
}

DropdownMenuItem<int?> _scopeItem(Store s, int? id) => DropdownMenuItem<int?>(value: id, child: Text(deptName(s, id), overflow: TextOverflow.ellipsis));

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

  String _show(DateTime t) => _allDay ? fmtDate(t) : '${fmtDate(t)} ${hhmm(t)}';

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
    Widget timeBtn(String label, DateTime v, void Function(DateTime) set) => OutlinedButton(
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48), alignment: Alignment.centerLeft, padding: const EdgeInsets.symmetric(horizontal: 12)),
          onPressed: () async {
            final t = await _pick(v);
            if (t != null) setState(() => set(t));
          },
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(label, style: TextStyle(fontSize: 11, color: n.mut)),
            Text(_show(v), overflow: TextOverflow.ellipsis),
          ]),
        );
    return LayoutBuilder(builder: (context, c) {
      final two = c.maxWidth >= 480;
      Widget pair(Widget a, Widget b) => two ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)]) : Column(children: [a, const SizedBox(height: 12), b]);
      return AlertDialog(
        title: Text(e == null ? 'Thêm lịch' : 'Sửa lịch'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextField(controller: _title, autofocus: e == null, maxLength: 120, decoration: const InputDecoration(labelText: 'Tên', hintText: 'Ví dụ: Họp giao ban tuần', counterText: '')),
              const SizedBox(height: 12),
              pair(
                DropdownButtonFormField<String>(
                  initialValue: _kind,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Loại'),
                  items: [for (final k in eventKinds.entries) DropdownMenuItem(value: k.key, child: Row(children: [Container(width: 8, height: 8, decoration: BoxDecoration(color: k.value.$2, shape: BoxShape.circle)), const SizedBox(width: 8), Text(k.value.$1)]))],
                  onChanged: (v) => setState(() => _kind = v ?? _kind),
                ),
                DropdownButtonFormField<int?>(
                  initialValue: _dept,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Dành cho'),
                  items: [for (final id in scopes) _scopeItem(s, id)],
                  onChanged: (v) => setState(() => _dept = v),
                ),
              ),
              SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Cả ngày', style: TextStyle(fontWeight: FontWeight.w700)), value: _allDay, onChanged: (v) => setState(() => _allDay = v)),
              pair(timeBtn('Bắt đầu', _start, (t) => _start = t), timeBtn('Kết thúc', _end, (t) => _end = t)),
              const SizedBox(height: 12),
              TextField(controller: _loc, maxLength: 160, decoration: const InputDecoration(labelText: 'Địa điểm / link họp', hintText: 'Phòng họp tầng 3 hoặc phòng thoại sảnh-chung', counterText: '')),
              const SizedBox(height: 12),
              TextField(controller: _desc, minLines: 3, maxLines: 6, maxLength: 2000, decoration: const InputDecoration(labelText: 'Ghi chú', counterText: '')),
              if (_err != null) ...[const SizedBox(height: 12), Text(_err!, style: TextStyle(color: n.bad))],
            ]),
          ),
        ),
        actions: [
          if (e != null) _DeleteButton(_delete, enabled: !_busy),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Thôi')),
          FilledButton(onPressed: _busy ? null : _save, child: Text(e == null ? 'Thêm vào lịch' : 'Lưu thay đổi')),
        ],
      );
    });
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
    Widget dateBtn(String label, DateTime v, void Function(DateTime) set) => OutlinedButton(
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48), alignment: Alignment.centerLeft, padding: const EdgeInsets.symmetric(horizontal: 12)),
          onPressed: () async {
            final d = await showDatePicker(context: context, initialDate: v, firstDate: DateTime(2000), lastDate: DateTime(2099));
            if (d != null) setState(() => set(d));
          },
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [Text(label, style: TextStyle(fontSize: 11, color: n.mut)), Text(fmtDate(v))]),
        );
    return LayoutBuilder(builder: (context, c) {
      final two = c.maxWidth >= 480;
      Widget pair(Widget a, Widget b) => two ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)]) : Column(children: [a, const SizedBox(height: 12), b]);
      final ownerUser = p?.ownerId == null ? null : s.userById(p!.ownerId!);
      return AlertDialog(
        title: Text(p == null ? 'Thêm kế hoạch' : p!.title),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_limited) ...[
                Text('${deptName(s, p!.deptId)} · hạn ${fmtDate(p!.due)}${ownerUser != null ? ' · phụ trách: ${ownerUser.name}' : ''}', style: TextStyle(color: n.mut)),
                if (p!.description.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(10)),
                    child: SelectableText(p!.description, style: const TextStyle(height: 1.45)),
                  ),
                const SizedBox(height: 12),
              ] else ...[
                TextField(controller: _title, autofocus: p == null, maxLength: 120, decoration: const InputDecoration(labelText: 'Tên kế hoạch', hintText: 'Ví dụ: Ra mắt sản phẩm quý I', counterText: '')),
                const SizedBox(height: 12),
                pair(
                  DropdownButtonFormField<int?>(
                    initialValue: _dept,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Phòng ban'),
                    items: [for (final id in scopes) _scopeItem(s, id)],
                    onChanged: (v) => setState(() {
                      _dept = v;
                      if (!_people(v).any((u) => u.id == _owner)) _owner = null;
                    }),
                  ),
                  DropdownButtonFormField<int?>(
                    key: ValueKey('owner-$_dept'),
                    initialValue: owner,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Người phụ trách'),
                    items: [
                      const DropdownMenuItem<int?>(value: null, child: Text('Chưa giao')),
                      for (final u in people) DropdownMenuItem<int?>(value: u.id, child: Text('${u.name} · ${_pos[u.position] ?? ''}', overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) => setState(() => _owner = v),
                  ),
                ),
                const SizedBox(height: 12),
                pair(dateBtn('Bắt đầu', _start, (d) => _start = d), dateBtn('Hạn hoàn thành', _due, (d) => _due = d)),
                const SizedBox(height: 12),
                TextField(controller: _desc, minLines: 3, maxLines: 6, maxLength: 2000, decoration: const InputDecoration(labelText: 'Mô tả', counterText: '')),
                const SizedBox(height: 12),
              ],
              pair(
                DropdownButtonFormField<String>(
                  initialValue: _status,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Trạng thái'),
                  items: [for (final k in planStatus.entries) DropdownMenuItem(value: k.key, child: Text(k.value))],
                  onChanged: _readOnly ? null : (v) => setState(() => _status = v ?? _status),
                ),
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text.rich(TextSpan(children: [const TextSpan(text: 'Tiến độ: '), TextSpan(text: '${_progress.round()}%', style: const TextStyle(fontWeight: FontWeight.w800))]), style: TextStyle(color: n.mut, fontSize: 13)),
                  Slider(value: _progress, max: 100, divisions: 20, onChanged: _readOnly ? null : (v) => setState(() => _progress = v)),
                ]),
              ),
              if (_readOnly) Text('Chỉ người phụ trách, người tạo hoặc trưởng phòng cập nhật được kế hoạch này.', style: TextStyle(color: n.faint, fontSize: 13)),
              if (_err != null) ...[const SizedBox(height: 12), Text(_err!, style: TextStyle(color: n.bad))],
            ]),
          ),
        ),
        actions: [
          if (p != null && p!.canEdit) _DeleteButton(_delete, enabled: !_busy),
          TextButton(onPressed: () => Navigator.pop(context), child: Text(_readOnly ? 'Đóng' : 'Thôi')),
          if (!_readOnly) FilledButton(onPressed: _busy ? null : _save, child: Text(p == null ? 'Tạo kế hoạch' : 'Lưu')),
        ],
      );
    });
  }
}
