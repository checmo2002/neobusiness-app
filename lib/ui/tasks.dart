import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart';
import 'daily_kit.dart';
import 'home_page.dart' show dueLabel;
import 'icons.dart';
import 'requests.dart' show vnDay, shiftMonth;

// Nhãn và màu giống bản web (PRIO, TST)
const prio = {'low': ('Thấp', Color(0xFF64748B)), 'normal': ('Bình thường', Color(0xFF2F6BFF)), 'high': ('Cao', Color(0xFFE0884F)), 'urgent': ('Gấp', Color(0xFFE5484D))};
const statusLabel = {'todo': 'Cần làm', 'doing': 'Đang làm', 'review': 'Chờ duyệt', 'done': 'Hoàn thành', 'cancelled': 'Đã huỷ'};
const ratings = [('ok', 'Đạt'), ('good', 'Tốt'), ('excellent', 'Xuất sắc')];

String dueText(DateTime d) => fmtWhen(d);

/// Hệ số điểm theo mức duyệt (RATE của server.js: điểm nhận = điểm việc × hệ số × (1 − % trừ trễ)).
const rateFactor = {'ok': 1.0, 'good': 1.2, 'excellent': 1.5};

/// Giải thích điểm nhận khác điểm việc: "10 điểm + thưởng Xuất sắc 5"; mức Đạt: "mức Đạt".
String scoreBreakdown(Task t) {
  final label = ratings.where((r) => r.$1 == t.rating).firstOrNull?.$2 ?? '';
  final bonus = (t.points * ((rateFactor[t.rating] ?? 1) - 1) * 10).round() / 10;
  if (bonus <= 0) return 'mức $label';
  return '${t.points} điểm + thưởng $label ${bonus == bonus.roundToDouble() ? bonus.round() : bonus}';
}
String _p2(int n) => n.toString().padLeft(2, '0');

/// Mở chi tiết một việc (hộp .modal-card.wide như web openTask).
Future<void> openTaskModal(BuildContext context, Store s, int id) => showWebModal(context, builder: (_) => TaskDetail(s, id));

/// Mục Công việc (renderTasks): đầu trang, thẻ Việc của tôi / Tôi giao / Cần duyệt / Toàn bộ / Bảng điểm.
class TasksPage extends StatefulWidget {
  const TasksPage(this.store, {super.key});
  final Store store;
  @override
  State<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends State<TasksPage> {
  String _tab = 'mine';
  String? _err;
  Store get s => widget.store;
  String get _box => _tab == 'points' ? 'mine' : _tab;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await s.loadTasks(_box);
      _err = null;
    } on ApiError catch (e) {
      _err = e.message;
    }
    if (mounted) setState(() {});
  }

  Future<void> _new() async {
    if (!s.tasks.containsKey('mine')) await _load();
    if (!mounted) return;
    final ok = await showWebModal<bool>(context, builder: (_) => TaskForm(s));
    if (ok == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final list = s.tasks[_box];
    final tabs = [
      ('mine', 'Việc của tôi', 'user'),
      ('assigned', 'Tôi giao', 'send'),
      ('review', 'Cần duyệt', 'check'),
      if (s.canAssignOthers) ('all', 'Toàn bộ', 'grid'),
      ('points', 'Bảng điểm', 'star'),
    ];
    Widget body;
    if (_tab == 'points') {
      body = _Points(s);
    } else if (_err != null && list == null) {
      body = webEmpty(context, _err!);
    } else if (list == null) {
      body = webEmpty(context, 'Đang tải…');
    } else if (_tab == 'mine') {
      body = ListView(padding: attBodyPad(context), children: [_Kanban(s, list)]);
    } else {
      final groups = _tab == 'review' ? [('review', 'Chờ bạn duyệt')] : [('open', 'Đang mở'), ('done', 'Đã xong')];
      body = ListView(padding: attBodyPad(context), children: [
        for (final g in groups)
          Builder(builder: (context) {
            final l = g.$1 == 'review' ? list : list.where((t) => g.$1 == 'done' ? t.status == 'done' : t.status != 'done').toList();
            return Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: WPanel(title: '${g.$2} · ${l.length}', titleGap: 4, children: [
                if (l.isEmpty)
                  Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: Text('Không có việc nào.', style: TextStyle(color: n.mut)))
                else
                  _Grid(min: 260, gap: 10, children: [for (final t in l) TaskCard(s, t, onTap: () => openTaskModal(context, s, t.id))]),
              ]),
            );
          }),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TopBar(s, 'Công việc', sub: 'Giao việc, theo dõi tiến độ, duyệt và cộng điểm đóng góp', icon: 'check', actions: [Btn.primary('Giao việc', icon: 'plus', onTap: _new)]),
      AttTabs<String>(tabs, _tab, (v) {
        setState(() => _tab = v);
        _load();
      }, badges: {'review': s.reviewCount}),
      Expanded(child: RefreshIndicator(onRefresh: _load, child: body)),
    ]);
  }
}

/// Lưới tự xếp cột như CSS grid repeat(auto-fill, minmax(min, 1fr)).
class _Grid extends StatelessWidget {
  const _Grid({required this.min, required this.gap, required this.children});
  final double min, gap;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
    final cols = ((c.maxWidth + gap) / (min + gap)).floor().clamp(1, 99);
    final w = (c.maxWidth - gap * (cols - 1)) / cols;
    return Wrap(spacing: gap, runSpacing: gap, children: [for (final ch in children) SizedBox(width: w, child: ch)]);
  });
}

/// .kanban: 4 cột (≤1200px: 2, điện thoại: 1), mỗi cột .kcol.
class _Kanban extends StatelessWidget {
  const _Kanban(this.s, this.list);
  final Store s;
  final List<Task> list;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final vw = MediaQuery.sizeOf(context).width;
    final per = vw <= 760 ? 1 : vw <= 1200 ? 2 : 4;
    final cols = [('todo', 'Cần làm', n.mut), ('doing', 'Đang làm', n.acct), ('review', 'Chờ duyệt', mix(warnOf(context), .8, n.tx)), ('done', 'Xong (30 ngày)', n.good)];
    Widget col((String, String, Color) c) {
      final l = list.where((t) => t.status == c.$1).toList();
      final folded = per < 4 && l.isEmpty; // màn hẹp: cột trống thu lại còn tiêu đề
      return Container(
        constraints: BoxConstraints(minHeight: folded ? 0 : 120),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: n.tx.withValues(alpha: .03), border: Border.all(color: n.line), borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 4),
            child: Row(children: [
              Expanded(child: Text(c.$2.toUpperCase(), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: .52, color: c.$3))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(999)),
                child: Text('${l.length}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.$3)),
              ),
            ]),
          ),
          for (final t in l) Padding(padding: const EdgeInsets.only(top: 8), child: TaskCard(s, t, onTap: () => openTaskModal(context, s, t.id))),
          if (l.isEmpty && !folded) Padding(padding: const EdgeInsets.fromLTRB(4, 16, 4, 8), child: Text('Trống', style: TextStyle(color: n.faint, fontSize: 13))),
        ]),
      );
    }

    final rows = <Widget>[];
    for (var i = 0; i < cols.length; i += per) {
      if (i > 0) rows.add(const SizedBox(height: 14));
      rows.add(Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var k = i; k < i + per; k++) ...[if (k > i) const SizedBox(width: 14), Expanded(child: col(cols[k]))],
      ]));
    }
    return Column(children: rows);
  }
}

/// .tk: thẻ việc có vạch màu ưu tiên bên trái.
class TaskCard extends StatefulWidget {
  const TaskCard(this.s, this.t, {super.key, required this.onTap, this.selected = false});
  final Store s;
  final Task t;
  final VoidCallback onTap;
  final bool selected;
  @override
  State<TaskCard> createState() => _TaskCardState();
}

class _TaskCardState extends State<TaskCard> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final t = widget.t;
    final s = widget.s;
    final p = prio[t.priority] ?? prio['normal']!;
    final who = s.userById(t.assigneeId);
    Widget tag(String text, {Color? fg, Color? bg, String? icon}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: bg ?? n.card2, borderRadius: BorderRadius.circular(6)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[NeoIcon(icon, size: 12, color: fg ?? n.mut), const SizedBox(width: 3)],
        Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg ?? n.mut)),
      ]),
    );
    final scored = t.status == 'done' && t.j['score'] != null;
    final border = widget.selected || _hover ? mix(n.acc, .5, n.line) : t.overdue ? mix(n.bad, .45, n.line) : n.line;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedSlide(
          duration: const Duration(milliseconds: 120),
          offset: Offset(0, _hover ? -.01 : 0),
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: n.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: border)),
            // vạch 3px màu ưu tiên (box-shadow inset 3px 0 0 --pc)
            foregroundDecoration: BoxDecoration(border: Border(left: BorderSide(color: p.$2, width: 3))),
            padding: const EdgeInsets.fromLTRB(14, 11, 12, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t.title, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, height: 1.35, color: n.tx)),
              const SizedBox(height: 7),
              Wrap(spacing: 6, runSpacing: 6, children: [
                if (t.priority != 'normal') tag(p.$1, fg: p.$2, bg: p.$2.withValues(alpha: .14)),
                if (t.due != null) tag(dueLabel(t), icon: 'clock', fg: t.overdue ? n.bad : null, bg: t.overdue ? n.bad.withValues(alpha: .14) : null),
                tag(scored ? '+${t.score} điểm' : '${t.points} điểm', fg: n.acct),
              ]),
              if (['doing', 'todo'].contains(t.status) && t.progress > 0) ...[
                const SizedBox(height: 7),
                ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: t.progress / 100, minHeight: 5, color: n.acc, backgroundColor: n.tx.withValues(alpha: .1))),
              ],
              const SizedBox(height: 7),
              Row(children: [
                Avatar(s, who, size: 20),
                const SizedBox(width: 6),
                Flexible(child: Text(who.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: n.mut, fontSize: 12))),
                if (t.creatorId != t.assigneeId) ...[
                  const Spacer(),
                  const SizedBox(width: 6),
                  Flexible(child: Text('giao bởi ${s.userById(t.creatorId).name}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: n.faint, fontSize: 12))),
                ],
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Chi tiết một việc (openTask của web): thông tin, tiến độ, nộp, duyệt, trả lại, trao đổi, sửa, huỷ.
class TaskDetail extends StatefulWidget {
  const TaskDetail(this.s, this.id, {super.key, this.onClose});
  final Store s;
  final int id;
  final VoidCallback? onClose;
  @override
  State<TaskDetail> createState() => _TaskDetailState();
}

class _TaskDetailState extends State<TaskDetail> {
  Map<String, dynamic>? _d;
  String? _err;
  double? _progress;
  bool _busy = false;
  bool _sureCancel = false;
  final _comment = TextEditingController();
  Store get s => widget.s;

  @override
  void initState() {
    super.initState();
    _load();
    s.addListener(_onStore);
  }

  @override
  void dispose() {
    s.removeListener(_onStore);
    _comment.dispose();
    super.dispose();
  }

  // có sự kiện "task" từ máy chủ thì danh sách đổi; tải lại chi tiết nếu việc này đổi
  int _seen = 0;
  void _onStore() {
    final t = s.tasks.values.expand((l) => l).where((t) => t.id == widget.id).firstOrNull;
    final stamp = (t?.j['updatedAt'] ?? 0) as int;
    if (t != null && stamp != _seen && _d != null) _load();
  }

  Future<void> _load() async {
    try {
      final d = await s.taskDetail(widget.id);
      _seen = ((d['task'] as Map)['updatedAt'] ?? 0) as int;
      if (mounted) {
        setState(() {
          _d = d;
          _err = null;
          _progress = null;
        });
      }
    } on ApiError catch (e) {
      if (mounted) setState(() => _err = e.message);
    }
  }

  Future<void> _run(Future<void> Function() f, [String? ok]) async {
    setState(() => _busy = true);
    try {
      await f();
      await _load();
      if (ok != null && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok)));
    } on ApiError catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _close() => widget.onClose != null ? widget.onClose!() : Navigator.of(context).maybePop();

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    if (_d == null) {
      return ModalBody(title: _err ?? 'Đang tải…', children: const [SizedBox(height: 40)]);
    }
    final t = Task((_d!['task'] as Map).cast<String, dynamic>());
    final can = (_d!['can'] as Map).cast<String, dynamic>();
    final comments = (_d!['comments'] as List).cast<Map<String, dynamic>>();
    final p = prio[t.priority] ?? prio['normal']!;
    final warn = warnOf(context);
    final penalty = ((s.boot['taskSettings'] ?? const {}) as Map)['penaltyPerDay'] as int? ?? 20;
    Widget meta(List<Widget> c) => Row(mainAxisSize: MainAxisSize.min, children: c);
    final mut = TextStyle(fontSize: 13, color: n.mut);
    final selfReview = t.reviewerId == t.assigneeId;
    return ModalBody(
      title: t.title,
      titleWidget: Row(children: [
        Container(width: 10, height: 10, margin: const EdgeInsets.only(right: 8), decoration: BoxDecoration(color: p.$2, shape: BoxShape.circle)),
        Expanded(child: Text(t.title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: n.tx))),
      ]),
      children: [
        const SizedBox(height: 12),
        Wrap(spacing: 14, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          WChip('${statusLabel[t.status] ?? t.status}${t.overdue ? ' · quá hạn' : ''}', tone: t.status == 'done' ? 'good' : t.status == 'review' ? 'warn' : t.overdue ? 'bad' : null),
          WChip(p.$1, color: p.$2),
          meta([Avatar(s, s.userById(t.assigneeId), size: 20), const SizedBox(width: 5), Text(s.userById(t.assigneeId).name, style: mut)]),
          Text('duyệt: ${t.reviewerId == null ? '' : s.userById(t.reviewerId!).name}', style: mut.copyWith(color: n.faint)),
          if (t.due != null) meta([NeoIcon('clock', size: 13, color: n.mut), const SizedBox(width: 5), Text(dueLabel(t), style: mut)]),
          meta([NeoIcon('star', size: 13, color: n.mut), const SizedBox(width: 5), Text('${t.points} điểm', style: mut)]),
        ]),
        if (t.description.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(12)),
            child: SelectableText(t.description, style: TextStyle(fontSize: 14, height: 1.5, color: n.tx)),
          ),
        ],
        if (t.status == 'done' && t.j['score'] != null && t.creatorId != t.assigneeId) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: mix(n.good, .12, n.card2), borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              NeoIcon('star', size: 18, color: n.good),
              const SizedBox(width: 10),
              Expanded(
                child: Text.rich(TextSpan(children: [
                  const TextSpan(text: 'Được '),
                  TextSpan(text: '+${t.score} điểm', style: const TextStyle(fontWeight: FontWeight.w700)),
                  TextSpan(text: ' · ${scoreBreakdown(t)}${(t.j['penalty'] ?? 0) != 0 ? ' · trừ ${t.j['penalty']}% vì nộp trễ ${t.lateDays} ngày' : ''}'),
                ]), style: TextStyle(color: n.tx)),
              ),
            ]),
          ),
        ],
        if (t.reviewNote.isNotEmpty && t.status == 'doing') ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(color: mix(warn, .13, n.card2), borderRadius: BorderRadius.circular(12), border: Border.all(color: warn.withValues(alpha: .4))),
            child: Row(children: [
              NeoIcon('alert', size: 16, color: warn),
              const SizedBox(width: 10),
              Expanded(child: Text('Bị trả lại: ${t.reviewNote}', style: TextStyle(fontSize: 13, color: n.tx))),
            ]),
          ),
        ],
        if (can['work'] == true) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: n.line)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text.rich(TextSpan(children: [
                    const TextSpan(text: 'Tiến độ '),
                    TextSpan(text: '${(_progress ?? t.progress.toDouble()).round()}%', style: TextStyle(color: n.tx, fontWeight: FontWeight.w800)),
                  ]), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: n.mut)),
                  SliderTheme(
                    data: SliderThemeData(trackHeight: 4, activeTrackColor: n.acc, inactiveTrackColor: n.card2, thumbColor: n.acc, overlayShape: SliderComponentShape.noOverlay),
                    child: Slider(
                      value: _progress ?? t.progress.toDouble(),
                      max: 100,
                      divisions: 10,
                      onChanged: _busy ? null : (v) => setState(() => _progress = v),
                      onChangeEnd: (v) => _run(() => s.taskWork(t.id, progress: v.round())),
                    ),
                  ),
                ]),
              ),
              const SizedBox(width: 12),
              Btn.primary(selfReview ? 'Hoàn thành' : 'Nộp để duyệt', icon: 'send', onTap: _busy
                  ? null
                  : () async {
                      final note = await askText(context, title: 'Nộp việc', icon: 'send', label: 'Ghi chú cho người duyệt (không bắt buộc)', area: true, ok: 'Nộp', allowEmpty: true);
                      if (note != null) _run(() => s.taskSubmit(t.id, note), selfReview ? 'Đã hoàn thành' : 'Đã nộp, chờ duyệt');
                    }),
            ]),
          ),
        ],
        if (can['review'] == true) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: mix(warn, .10, n.card2), borderRadius: BorderRadius.circular(12)),
            child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('Đánh giá:', style: TextStyle(fontWeight: FontWeight.w700, color: n.tx)),
              for (final r in [('ok', 'Đạt ×1'), ('good', 'Tốt ×1.2'), ('excellent', 'Xuất sắc ×1.5')])
                Btn(r.$2, small: true, kind: BtnKind.good, onTap: _busy ? null : () => _run(() => s.taskReview(t.id, r.$1, ''), 'Đã duyệt')),
              Btn('Trả lại', small: true, kind: BtnKind.danger, onTap: _busy
                  ? null
                  : () async {
                      final note = await askText(context, title: 'Trả lại việc', icon: 'alert', label: 'Cần sửa gì?', area: true, danger: true, ok: 'Trả lại');
                      if (note != null && note.isNotEmpty) _run(() => s.taskReview(t.id, 'return', note), 'Đã trả lại');
                    }),
              if (t.lateDays > 0) Text('Nộp trễ ${t.lateDays} ngày → trừ ${(t.lateDays * penalty).clamp(0, 100)}%', style: TextStyle(fontSize: 13, color: n.faint)),
            ]),
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 24, 0, 6),
          child: Text('TRAO ĐỔI VÀ LỊCH SỬ', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .66, color: n.faint)),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 260),
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final c in comments)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Builder(builder: (context) {
                    final u = s.userById(c['userId'] as int);
                    final at = DateTime.fromMillisecondsSinceEpoch(c['at'] as int);
                    final time = Text(fmtWhen(at), style: TextStyle(fontSize: 11, color: n.faint));
                    if (c['kind'] == 'event') {
                      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Container(width: 8, height: 8, margin: const EdgeInsets.fromLTRB(9, 5, 9, 5), decoration: BoxDecoration(color: n.line, shape: BoxShape.circle)),
                        const SizedBox(width: 10),
                        Expanded(child: Text.rich(TextSpan(children: [TextSpan(text: u.name, style: const TextStyle(fontWeight: FontWeight.w700)), TextSpan(text: ' ${c['body'] ?? ''}')]), style: TextStyle(fontSize: 13, color: n.mut))),
                        const SizedBox(width: 10),
                        time,
                      ]);
                    }
                    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Avatar(s, u, size: 26),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(u.name, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: n.tx)),
                          const SizedBox(height: 2),
                          SelectableText(c['body'] as String? ?? '', style: TextStyle(fontSize: 13, color: n.tx)),
                        ]),
                      ),
                      const SizedBox(width: 10),
                      time,
                    ]);
                  }),
                ),
            ]),
          ),
        ),
        if (t.status != 'cancelled') ...[
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: SizedBox(
                height: 40,
                child: TextField(
                  controller: _comment,
                  maxLength: 2000,
                  style: TextStyle(fontSize: 15, color: n.tx),
                  decoration: flInput(context, hint: 'Viết trao đổi…', dense: true).copyWith(counterText: ''),
                  onSubmitted: (_) => _send(t.id),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Btn('Gửi', onTap: _busy ? null : () => _send(t.id)),
          ]),
        ],
        if (can['cancel'] == true || can['edit'] == true)
          formActions([
            if (can['cancel'] == true)
              Btn(_sureCancel ? 'Bấm lần nữa để huỷ' : 'Huỷ việc', kind: BtnKind.danger, onTap: _busy
                  ? null
                  : () {
                      if (!_sureCancel) return setState(() => _sureCancel = true);
                      _run(() => s.taskCancel(t.id), 'Đã huỷ việc').then((_) {
                        if (mounted) _close();
                      });
                    }),
            if (can['edit'] == true)
              Btn('Sửa', icon: 'edit', iconSize: 15, onTap: () async {
                final ok = await showWebModal<bool>(context, builder: (_) => TaskForm(s, task: t));
                if (ok == true) _load();
              }),
          ]),
      ],
    );
  }

  void _send(int id) {
    final b = _comment.text.trim();
    if (b.isEmpty || _busy) return;
    _comment.clear();
    _run(() => s.taskComment(id, b));
  }
}

/// Giao việc mới / sửa việc (openTaskForm của web).
class TaskForm extends StatefulWidget {
  const TaskForm(this.s, {super.key, this.task});
  final Store s;
  final Task? task;
  @override
  State<TaskForm> createState() => _TaskFormState();
}

class _TaskFormState extends State<TaskForm> {
  late final _title = TextEditingController(text: widget.task?.title ?? '');
  late final _desc = TextEditingController(text: widget.task?.description ?? '');
  late final _points = TextEditingController(text: '${widget.task?.points ?? 5}');
  late int _assignee = widget.task?.assigneeId ?? widget.s.myId;
  late int _reviewer = widget.task?.reviewerId ?? widget.s.myId;
  late DateTime? _due = widget.task?.due;
  late String _prio = widget.task?.priority ?? 'normal';
  late int? _plan = widget.task?.planId;
  bool _busy = false;
  String? _err;
  Store get s => widget.s;

  Future<void> _pickDue() async {
    final now = DateTime.now();
    final d = await showDatePicker(context: context, initialDate: _due ?? now, firstDate: DateTime(now.year - 1), lastDate: DateTime(now.year + 3));
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_due ?? DateTime(d.year, d.month, d.day, 17, 30)));
    setState(() => _due = DateTime(d.year, d.month, d.day, t?.hour ?? 17, t?.minute ?? 30));
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) return setState(() => _err = 'Nhập tên công việc');
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      await s.saveTask({
        'title': _title.text,
        'description': _desc.text,
        'assigneeId': _assignee,
        'reviewerId': _reviewer,
        'dueAt': _due?.millisecondsSinceEpoch,
        'priority': _prio,
        'points': int.tryParse(_points.text) ?? 5,
        'planId': _plan,
      }, id: widget.task?.id);
      if (mounted) Navigator.pop(context, true);
    } on ApiError catch (e) {
      setState(() => _err = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final people = s.users.values.where((u) => !u.bot).toList();
    String dept(int? id) => s.departments.where((d) => d['id'] == id).firstOrNull?['name'] as String? ?? '';
    Widget pair(List<(int, Widget)> items) => LayoutBuilder(builder: (context, c) {
      // .row flex-wrap: ô co giãn (flex) xuống dòng khi hẹp
      if (c.maxWidth < 420) return Column(children: [for (final i in items) Padding(padding: const EdgeInsets.only(bottom: 12), child: i.$2)]);
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var k = 0; k < items.length; k++) ...[
            if (k > 0) const SizedBox(width: 10),
            items[k].$1 == 0 ? SizedBox(width: 110, child: items[k].$2) : Expanded(flex: items[k].$1, child: items[k].$2),
          ],
        ]),
      );
    });
    return ModalBody(
      title: widget.task == null ? 'Giao việc' : 'Sửa công việc',
      icon: widget.task == null ? 'check' : 'edit',
      children: [
        const SizedBox(height: 14),
        Fl('Tên công việc', TextField(controller: _title, autofocus: autoKeyboard, maxLength: 160, style: flText, decoration: flInput(context, hint: 'Ví dụ: Gửi báo giá cho khách Sao Mai').copyWith(counterText: ''))),
        const SizedBox(height: 12),
        Fl('Mô tả', TextField(controller: _desc, minLines: 3, maxLines: 8, maxLength: 4000, style: flText, decoration: flInput(context).copyWith(counterText: ''))),
        const SizedBox(height: 12),
        pair([
          (1, Fl('Người nhận', FlSelect<int>(_assignee, [for (final u in people) (u.id, '${u.name}${u.id == s.myId ? ' (tôi)' : ''} · ${dept(u.deptId)}')], (v) => setState(() => _assignee = v ?? _assignee)))),
          (1, Fl('Người duyệt', FlSelect<int>(_reviewer, [for (final u in people) (u.id, '${u.name}${u.id == s.myId ? ' (tôi)' : ''}')], (v) => setState(() => _reviewer = v ?? _reviewer)))),
        ]),
        pair([
          (
            3,
            Fl(
              'Hạn chót',
              InkWell(
                onTap: _pickDue,
                borderRadius: BorderRadius.circular(10),
                child: InputDecorator(
                  decoration: flInput(context, suffix: _due == null ? Padding(padding: const EdgeInsets.all(12), child: NeoIcon('calendar', size: 16, color: n.mut)) : Ib('x', iconSize: 15, tip: 'Bỏ hạn chót', onTap: () => setState(() => _due = null))),
                  child: Text(_due == null ? 'dd/mm/yyyy --:--' : '${_p2(_due!.day)}/${_p2(_due!.month)}/${_due!.year} ${hhmm(_due!)}', style: flText.copyWith(color: _due == null ? n.faint : n.tx)),
                ),
              ),
            ),
          ),
          (2, Fl('Ưu tiên', FlSelect<String>(_prio, [for (final e in prio.entries) (e.key, e.value.$1)], (v) => setState(() => _prio = v ?? _prio)))),
          (0, Fl('Điểm', TextField(controller: _points, keyboardType: TextInputType.number, style: flText, decoration: flInput(context)))),
        ]),
        Fl('Thuộc kế hoạch / dự án', FlSelect<int?>(_plan, [(null, 'Không'), for (final p in s.plans) (p['id'] as int, p['title'] as String? ?? '')], (v) => setState(() => _plan = v))),
        const SizedBox(height: 12),
        Text.rich(
          TextSpan(children: [
            WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: const EdgeInsets.only(right: 4), child: NeoIcon('clock', size: 13, color: n.mut))),
            TextSpan(text: 'Nộp trễ hạn bị trừ ${((s.boot['taskSettings'] ?? const {}) as Map)['penaltyPerDay'] ?? 20}% điểm mỗi ngày. Duyệt mức Tốt ×1.2, Xuất sắc ×1.5.'),
          ]),
          style: TextStyle(color: n.mut, fontSize: 13),
        ),
        if (_err != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_err!, style: TextStyle(color: n.bad, fontSize: 14, fontWeight: FontWeight.w600))),
        formActions([
          Btn('Huỷ', onTap: () => Navigator.pop(context)),
          Btn.primary(widget.task == null ? 'Giao việc' : 'Lưu', onTap: _busy ? null : _save),
        ]),
      ],
    );
  }
}

/// Bảng điểm (drawPoints): bục 3 người, bảng xếp hạng, điểm của tôi, quy tắc (lãnh đạo).
class _Points extends StatefulWidget {
  const _Points(this.s);
  final Store s;
  @override
  State<_Points> createState() => _PointsState();
}

class _PointsState extends State<_Points> {
  String _period = 'month';
  String _ref = vnDay().substring(0, 7);
  Map<String, dynamic>? _d;
  final _pen = TextEditingController(), _per10 = TextEditingController();
  Store get s => widget.s;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = (await s.api.get('/api/points?period=$_period&ref=$_ref') as Map).cast<String, dynamic>();
      final st = (d['settings'] ?? const {}) as Map;
      _pen.text = '${st['penaltyPerDay'] ?? 20}';
      _per10.text = '${st['pointsPer10m'] ?? 1}';
      if (mounted) setState(() => _d = d);
    } on ApiError catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _award() async {
    final ok = await showWebModal<bool>(context, builder: (_) => _AwardForm(s));
    if (ok == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final d = _d;
    if (d == null) return webEmpty(context, 'Đang tải…');
    final board = (d['board'] as List).cast<Map>();
    final mine = (d['mine'] as List).cast<Map>();
    final top = board.take(3).toList();
    final maxP = board.fold<num>(1, (a, b) => (b['points'] as num) > a ? b['points'] as num : a);
    final step = _period == 'year' ? 12 : _period == 'quarter' ? 3 : 1;
    final phone = isPhone(context);
    final lead = ['chu_tich', 'pho_chu_tich', 'tong_giam_doc', 'pho_tong_giam_doc', 'thanh_vien_bld', 'truong_phong', 'pho_phong', 'truong_nhom'].contains(s.me['position']) || s.me['isAdmin'] == true;
    const kind = {'task': ('check', 'Hoàn thành việc'), 'sales': ('briefcase', 'Doanh số'), 'bonus': ('star', 'Thưởng'), 'penalty': ('alert', 'Phạt')};
    Widget pd(int i) {
      final u = s.userById(top[i]['userId'] as int);
      const medal = [Color(0xFFF5C400), Color(0xFFC9CED6), Color(0xFFE0A36B)];
      return Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
        Container(
          constraints: BoxConstraints(minWidth: phone ? 0 : 120),
          padding: EdgeInsets.fromLTRB(phone ? 10 : 18, i == 0 ? 22 : (phone ? 12 : 14), phone ? 10 : 18, 12),
          decoration: BoxDecoration(
            color: i == 0 ? null : n.card2,
            gradient: i == 0 ? LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [mix(const Color(0xFFF5C400), .22, n.card2), n.card2]) : null,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Avatar(s, u, size: i == 0 ? 64 : 50),
            const SizedBox(height: 4),
            Text(u.name, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: n.tx)),
            const SizedBox(height: 4),
            Text('${top[i]['points']} điểm', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: n.mut)),
          ]),
        ),
        Positioned(
          top: -10,
          child: Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: medal[i], shape: BoxShape.circle),
            child: Text('${i + 1}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF1C1404))),
          ),
        ),
      ]);
    }

    final left = WPanel(children: [
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Seg<String>(const [('month', 'Tháng', null), ('quarter', 'Quý', null), ('year', 'Năm', null)], _period, (v) {
          setState(() => _period = v);
          _load();
        }),
        Ib('chevL', tip: 'Trước', onTap: () {
          _ref = shiftMonth(_ref, -step);
          _load();
        }),
        Text(d['label'] as String? ?? '', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: n.tx)),
        Ib('chevR', tip: 'Sau', onTap: () {
          _ref = shiftMonth(_ref, step);
          _load();
        }),
        if (d['canAward'] == true) Btn('Thưởng / phạt điểm', icon: 'star', iconSize: 15, onTap: _award),
      ]),
      const SizedBox(height: 14),
      if (top.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 6, 0, 18),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (final i in [1, 0, 2].where((i) => i < top.length)) Padding(padding: EdgeInsets.symmetric(horizontal: phone ? 4 : 8), child: pd(i)),
          ]),
        ),
      if (board.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 15), child: Text('Chưa có ai có điểm trong kỳ này.', style: TextStyle(color: n.mut))),
      for (var i = 0; i < board.length; i++)
        Builder(builder: (context) {
          final b = board[i];
          final u = s.userById(b['userId'] as int);
          final me = b['userId'] == s.myId;
          return Container(
            margin: const EdgeInsets.only(bottom: 2),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            decoration: BoxDecoration(color: me ? n.acc.withValues(alpha: .10) : null, borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              SizedBox(width: phone ? 24 : 28, child: Text('${i + 1}', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w800, color: n.faint))),
              const SizedBox(width: 10),
              Avatar(s, u, size: 28),
              const SizedBox(width: 10),
              SizedBox(
                width: phone ? null : 220,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(u.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, color: n.tx)),
                  Text('${s.departments.where((x) => x['id'] == u.deptId).firstOrNull?['name'] ?? ''} · ${b['tasks']} việc', style: TextStyle(fontSize: 12, color: n.mut)),
                ]),
              ),
              if (!phone) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(value: ((b['points'] as num) / maxP).clamp(.02, 1).toDouble(), minHeight: 8, color: n.acc, backgroundColor: n.tx.withValues(alpha: .08)),
                  ),
                ),
              ] else
                const Spacer(),
              const SizedBox(width: 10),
              SizedBox(width: phone ? 50 : 60, child: Text('${b['points']}', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.w700, color: n.tx))),
            ]),
          );
        }),
    ]);
    final right = WPanel(title: 'Điểm của tôi', titleGap: 4, children: [
      Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(14)),
        child: Column(children: [
          Text('${d['total']}', style: TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: n.tx, height: 1.25)),
          Text('tổng điểm đóng góp', style: TextStyle(color: n.mut, fontSize: 13)),
        ]),
      ),
      if (mine.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 15), child: Text('Hoàn thành việc được giao để có điểm.', style: TextStyle(color: n.mut))),
      ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 380),
        child: SingleChildScrollView(
          child: Column(children: [
            for (final x in mine)
              Builder(builder: (context) {
                final neg = (x['delta'] as num) < 0;
                final k = kind[x['kind']] ?? kind['bonus']!;
                final at = DateTime.fromMillisecondsSinceEpoch(x['at'] as int);
                return Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(children: [
                    NeoIcon(k.$1, size: 15, color: neg ? n.bad : n.good),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(x['reason'] as String? ?? '', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: n.tx)),
                        Text('${k.$2} · ${dayMonth(at)}', style: TextStyle(fontSize: 13, color: n.mut)),
                      ]),
                    ),
                    Text('${neg ? '' : '+'}${x['delta']}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: neg ? n.bad : n.good)),
                  ]),
                );
              }),
          ]),
        ),
      ),
      if (lead)
        _Details(
          'Quy tắc tính điểm',
          children: [
            Fl('Trừ điểm mỗi ngày nộp trễ (%)', TextField(controller: _pen, keyboardType: TextInputType.number, style: flText, decoration: flInput(context))),
            const SizedBox(height: 12),
            Fl('Điểm doanh số mỗi 10 triệu hợp đồng ký', TextField(controller: _per10, keyboardType: TextInputType.number, style: flText, decoration: flInput(context))),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: Btn('Lưu quy tắc', onTap: () async {
                try {
                  await s.api.post('/api/perf/settings', {'penaltyPerDay': num.tryParse(_pen.text) ?? 20, 'pointsPer10m': num.tryParse(_per10.text) ?? 1});
                  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Đã lưu quy tắc')));
                } on ApiError catch (e) {
                  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
                }
              }),
            ),
          ],
        ),
    ]);
    final wideCols = MediaQuery.sizeOf(context).width > 1100;
    return ListView(padding: attBodyPad(context), children: [
      if (wideCols)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: left),
          const SizedBox(width: 16),
          SizedBox(width: 380, child: right),
        ])
      else ...[left, const SizedBox(height: 16), right],
    ]);
  }
}

class _AwardForm extends StatefulWidget {
  const _AwardForm(this.s);
  final Store s;
  @override
  State<_AwardForm> createState() => _AwardFormState();
}

class _AwardFormState extends State<_AwardForm> {
  late int? _user = widget.s.users.values.where((u) => u.id != widget.s.myId).firstOrNull?.id;
  final _delta = TextEditingController(text: '5'), _reason = TextEditingController();
  String? _err;
  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    String dept(int? id) => s.departments.where((d) => d['id'] == id).firstOrNull?['name'] as String? ?? '';
    return ModalBody(title: 'Thưởng / phạt điểm', icon: 'star', children: [
      const SizedBox(height: 14),
      Fl('Người nhận', FlSelect<int?>(_user, [for (final u in s.users.values.where((u) => u.id != s.myId)) (u.id, '${u.name} · ${dept(u.deptId)}')], (v) => setState(() => _user = v))),
      const SizedBox(height: 12),
      Fl('Số điểm (âm là phạt)', TextField(controller: _delta, keyboardType: const TextInputType.numberWithOptions(signed: true, decimal: true), style: flText, decoration: flInput(context))),
      const SizedBox(height: 12),
      Fl('Lý do', TextField(controller: _reason, maxLength: 200, style: flText, decoration: flInput(context, hint: 'Ví dụ: Chốt được khách lớn').copyWith(counterText: ''))),
      if (_err != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_err!, style: TextStyle(color: context.neo.bad, fontWeight: FontWeight.w600))),
      formActions([
        Btn('Huỷ', onTap: () => Navigator.pop(context)),
        Btn.primary('Lưu', onTap: () async {
          if (_user == null || _reason.text.trim().isEmpty) return setState(() => _err = 'Nhập lý do');
          try {
            await s.api.post('/api/points', {'userId': _user, 'delta': num.tryParse(_delta.text) ?? 0, 'reason': _reason.text.trim()});
            if (context.mounted) Navigator.pop(context, true);
          } on ApiError catch (e) {
            setState(() => _err = e.message);
          }
        }),
      ]),
    ]);
  }
}

/// `details.pt-set`: dòng tóm tắt bấm để mở.
class _Details extends StatefulWidget {
  const _Details(this.summary, {required this.children});
  final String summary;
  final List<Widget> children;
  @override
  State<_Details> createState() => _DetailsState();
}

class _DetailsState extends State<_Details> {
  bool _open = false;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(
          button: true,
          expanded: _open,
          child: GestureDetector(
            onTap: () => setState(() => _open = !_open),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Row(children: [
                RotatedBox(quarterTurns: _open ? 1 : 0, child: CustomPaint(size: const Size(8, 9), painter: _Tri(n.mut))),
                const SizedBox(width: 4),
                Text(widget.summary, style: TextStyle(color: n.mut, fontWeight: FontWeight.w600, fontSize: 13)),
              ]),
            ),
          ),
        ),
        if (_open) ...[const SizedBox(height: 10), ...widget.children],
      ]),
    );
  }
}

/// Tam giác ▶ của `summary`.
class _Tri extends CustomPainter {
  _Tri(this.c);
  final Color c;
  @override
  void paint(Canvas canvas, Size s) => canvas.drawPath(Path()..moveTo(0, 0)..lineTo(s.width, s.height / 2)..lineTo(0, s.height)..close(), Paint()..color = c);
  @override
  bool shouldRepaint(_Tri o) => o.c != c;
}
