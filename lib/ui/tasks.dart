import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart';

// Nhãn và màu giống bản web
const prio = {'low': ('Thấp', Color(0xFF64748B)), 'normal': ('Bình thường', Color(0xFF2F6BFF)), 'high': ('Cao', Color(0xFFE0884F)), 'urgent': ('Gấp', Color(0xFFE5484D))};
const statusLabel = {'todo': 'Cần làm', 'doing': 'Đang làm', 'review': 'Chờ duyệt', 'done': 'Xong', 'cancelled': 'Đã huỷ'};
const boxes = [('mine', 'Của tôi'), ('assigned', 'Tôi giao'), ('review', 'Cần duyệt'), ('all', 'Tất cả')];
const ratings = [('ok', 'Đạt'), ('good', 'Tốt'), ('excellent', 'Xuất sắc')];

String dueText(DateTime d) => '${hhmm(d)} ${d.day}/${d.month}${d.year != DateTime.now().year ? '/${d.year}' : ''}';

/// Mục Công việc: hộp việc, bảng theo trạng thái, chi tiết việc ở cột phải (máy tính) hoặc trang riêng (điện thoại).
class TasksPage extends StatefulWidget {
  const TasksPage(this.store, {super.key});
  final Store store;
  @override
  State<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends State<TasksPage> {
  String _box = 'mine';
  int? _open;
  String? _err;
  Store get s => widget.store;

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

  void _openTask(int id, bool wide) {
    if (wide) {
      setState(() => _open = id);
    } else {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => Scaffold(appBar: AppBar(title: const Text('Công việc')), body: TaskDetail(s, id))));
    }
  }

  Future<void> _new() async {
    final ok = await showDialog<bool>(context: context, builder: (_) => TaskForm(s));
    if (ok == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final list = s.tasks[_box];
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 1000;
      final board = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          child: Wrap(spacing: 12, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
            const Text('Công việc', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: [for (final b in boxes) ButtonSegment(value: b.$1, label: Text(b.$1 == 'review' && s.reviewCount > 0 ? '${b.$2} (${s.reviewCount})' : b.$2))],
              selected: {_box},
              onSelectionChanged: (v) {
                setState(() {
                  _box = v.first;
                  _open = null;
                });
                _load();
              },
            ),
            FilledButton.icon(onPressed: _new, icon: const Icon(Icons.add), label: const Text('Giao việc')),
          ]),
        ),
        if (_err != null) Padding(padding: const EdgeInsets.all(20), child: Text(_err!, style: TextStyle(color: n.bad))),
        Expanded(
          child: list == null
              ? const Center(child: CircularProgressIndicator())
              : list.isEmpty
                  ? Center(child: Text(_box == 'review' ? 'Không có việc nào chờ bạn duyệt' : 'Chưa có việc nào', style: TextStyle(color: n.mut)))
                  : wide
                      ? _Board(s, list, open: _open, onOpen: (id) => _openTask(id, true))
                      : RefreshIndicator(onRefresh: _load, child: _List(s, list, onOpen: (id) => _openTask(id, false))),
        ),
      ]);
      if (!wide || _open == null) return board;
      return Row(children: [
        Expanded(child: board),
        VerticalDivider(width: 1, color: n.line),
        SizedBox(width: 420, child: TaskDetail(s, _open!, key: ValueKey(_open), onClose: () => setState(() => _open = null))),
      ]);
    });
  }
}

class _Board extends StatelessWidget {
  const _Board(this.s, this.list, {required this.open, required this.onOpen});
  final Store s;
  final List<Task> list;
  final int? open;
  final void Function(int) onOpen;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final st in ['todo', 'doing', 'review', 'done'])
          Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(color: n.side, borderRadius: BorderRadius.circular(14), border: Border.all(color: n.line)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
                  child: Text('${statusLabel[st]} · ${list.where((t) => t.status == st).length}', style: TextStyle(fontWeight: FontWeight.w800, color: n.mut, fontSize: 13)),
                ),
                Expanded(
                  child: ListView(padding: const EdgeInsets.fromLTRB(8, 0, 8, 8), children: [
                    for (final t in list.where((t) => t.status == st)) TaskCard(s, t, selected: t.id == open, onTap: () => onOpen(t.id)),
                  ]),
                ),
              ]),
            ),
          ),
      ]),
    );
  }
}

class _List extends StatelessWidget {
  const _List(this.s, this.list, {required this.onOpen});
  final Store s;
  final List<Task> list;
  final void Function(int) onOpen;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 16), children: [
      for (final st in ['todo', 'doing', 'review', 'done'])
        if (list.any((t) => t.status == st)) ...[
          Padding(padding: const EdgeInsets.fromLTRB(6, 14, 6, 6), child: Text(statusLabel[st]!, style: TextStyle(fontWeight: FontWeight.w800, color: n.mut, fontSize: 13))),
          for (final t in list.where((t) => t.status == st)) TaskCard(s, t, onTap: () => onOpen(t.id)),
        ],
    ]);
  }
}

class TaskCard extends StatelessWidget {
  const TaskCard(this.s, this.t, {super.key, required this.onTap, this.selected = false});
  final Store s;
  final Task t;
  final VoidCallback onTap;
  final bool selected;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final p = prio[t.priority] ?? prio['normal']!;
    final who = s.userById(t.assigneeId);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: n.card,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            // viền đều một màu (Flutter không cho bo góc với viền nhiều màu); vạch màu ưu tiên vẽ riêng bên trái
            foregroundDecoration: BoxDecoration(border: Border(left: BorderSide(color: p.$2, width: 3))),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: selected ? n.acc : n.line)),
            clipBehavior: Clip.antiAlias,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t.title, style: const TextStyle(fontWeight: FontWeight.w700, height: 1.3), maxLines: 3, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 8),
              Row(children: [
                Avatar(s, who, size: 20),
                const SizedBox(width: 6),
                Expanded(child: Text(who.name, overflow: TextOverflow.ellipsis, style: TextStyle(color: n.mut, fontSize: 12))),
                if (t.due != null) ...[
                  Icon(Icons.schedule, size: 14, color: t.overdue ? n.bad : n.faint),
                  const SizedBox(width: 3),
                  Text(dueText(t.due!), style: TextStyle(fontSize: 12, color: t.overdue ? n.bad : n.mut, fontWeight: t.overdue ? FontWeight.w700 : null)),
                ],
              ]),
              if (t.status == 'doing' && t.progress > 0) ...[
                const SizedBox(height: 8),
                ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: t.progress / 100, minHeight: 5, color: n.acc, backgroundColor: n.card2)),
              ],
              if (t.status == 'done' && t.score > 0) ...[
                const SizedBox(height: 6),
                Text('+${t.score} điểm', style: TextStyle(color: n.good, fontSize: 12, fontWeight: FontWeight.w700)),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

/// Chi tiết một việc: thông tin, cập nhật tiến độ, nộp, duyệt, trả lại, sửa, huỷ, bình luận.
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

  Future<String?> _ask(String title, String hint, {bool required = false}) => showDialog<String>(context: context, builder: (_) => _NoteDialog(title, hint, required: required));

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    if (_err != null) return Center(child: Text(_err!, style: TextStyle(color: n.bad)));
    if (_d == null) return const Center(child: CircularProgressIndicator());
    final t = Task((_d!['task'] as Map).cast<String, dynamic>());
    final can = (_d!['can'] as Map).cast<String, dynamic>();
    final comments = (_d!['comments'] as List).cast<Map<String, dynamic>>();
    final p = prio[t.priority] ?? prio['normal']!;
    final plan = s.plans.where((x) => x['id'] == t.planId).firstOrNull;
    Widget row(String k, Widget v) => Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(children: [SizedBox(width: 96, child: Text(k, style: TextStyle(color: n.mut, fontSize: 13))), Expanded(child: v)]));
    Widget person(int? id) => id == null ? const Text('—') : Row(children: [Avatar(s, s.userById(id), size: 20), const SizedBox(width: 6), Flexible(child: Text(s.userById(id).name, overflow: TextOverflow.ellipsis))]);
    return Container(
      color: n.side,
      child: ListView(padding: const EdgeInsets.all(20), children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: SelectableText(t.title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, height: 1.3))),
          if (widget.onClose != null) IconButton(tooltip: 'Đóng', onPressed: widget.onClose, icon: const Icon(Icons.close)),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          _Chip(statusLabel[t.status] ?? t.status, t.status == 'done' ? n.good : (t.status == 'review' ? const Color(0xFFE0884F) : n.mut)),
          _Chip(p.$1, p.$2),
          if (t.overdue) _Chip('Trễ hạn', n.bad),
          if (t.status == 'done' && t.rating.isNotEmpty) _Chip('${ratings.firstWhere((r) => r.$1 == t.rating, orElse: () => (t.rating, t.rating)).$2} · +${t.score} điểm', n.good),
        ]),
        const SizedBox(height: 14),
        row('Người làm', person(t.assigneeId)),
        row('Người giao', person(t.creatorId)),
        row('Người duyệt', person(t.reviewerId)),
        row('Hạn chót', Text(t.due == null ? 'Không có' : dueText(t.due!), style: TextStyle(color: t.overdue ? n.bad : null, fontWeight: t.overdue ? FontWeight.w700 : null))),
        row('Điểm', Text('${t.points}')),
        if (plan != null) row('Kế hoạch', Text(plan['title'] as String? ?? '')),
        if (t.description.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: n.card, borderRadius: BorderRadius.circular(10), border: Border.all(color: n.line)), child: SelectableText(t.description, style: const TextStyle(height: 1.45))),
        ],
        if (t.reviewNote.isNotEmpty && t.status != 'done') ...[
          const SizedBox(height: 10),
          Text('Người duyệt dặn: ${t.reviewNote}', style: TextStyle(color: const Color(0xFFE0884F), fontWeight: FontWeight.w600)),
        ],
        // ---- người làm: tiến độ, nộp
        if (can['work'] == true) ...[
          const SizedBox(height: 16),
          Text('Tiến độ ${(_progress ?? t.progress.toDouble()).round()}%', style: const TextStyle(fontWeight: FontWeight.w700)),
          Slider(
            value: _progress ?? t.progress.toDouble(),
            max: 100,
            divisions: 20,
            onChanged: _busy ? null : (v) => setState(() => _progress = v),
            onChangeEnd: (v) => _run(() => s.taskWork(t.id, progress: v.round())),
          ),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (t.status == 'todo') OutlinedButton.icon(onPressed: _busy ? null : () => _run(() => s.taskWork(t.id, status: 'doing')), icon: const Icon(Icons.play_arrow), label: const Text('Bắt đầu làm')),
            FilledButton.icon(
              onPressed: _busy
                  ? null
                  : () async {
                      final note = await _ask(t.reviewerId == s.myId ? 'Hoàn thành việc' : 'Nộp việc', 'Ghi chú cho người duyệt (không bắt buộc)');
                      if (note != null) _run(() => s.taskSubmit(t.id, note), t.reviewerId == s.myId ? 'Đã hoàn thành' : 'Đã nộp, chờ duyệt');
                    },
              icon: const Icon(Icons.check),
              label: Text(t.reviewerId == s.myId ? 'Hoàn thành' : 'Nộp việc'),
            ),
          ]),
        ],
        // ---- người duyệt
        if (can['review'] == true) ...[
          const SizedBox(height: 16),
          const Text('Duyệt việc', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final r in ratings)
              FilledButton.tonal(
                onPressed: _busy
                    ? null
                    : () async {
                        final note = await _ask('Duyệt: ${r.$2}', 'Nhận xét (không bắt buộc)');
                        if (note != null) _run(() => s.taskReview(t.id, r.$1, note), 'Đã duyệt');
                      },
                child: Text(r.$2),
              ),
            OutlinedButton(
              onPressed: _busy
                  ? null
                  : () async {
                      final note = await _ask('Trả lại để làm tiếp', 'Ghi rõ cần sửa gì', required: true);
                      if (note != null) _run(() => s.taskReview(t.id, 'return', note), 'Đã trả lại');
                    },
              child: const Text('Trả lại'),
            ),
          ]),
        ],
        if (can['edit'] == true || can['cancel'] == true) ...[
          const SizedBox(height: 12),
          Wrap(spacing: 8, children: [
            if (can['edit'] == true)
              TextButton.icon(
                onPressed: () async {
                  final ok = await showDialog<bool>(context: context, builder: (_) => TaskForm(s, task: t));
                  if (ok == true) _load();
                },
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Sửa'),
              ),
            if (can['cancel'] == true)
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: n.bad),
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: const Text('Huỷ việc này?'),
                      content: const Text('Việc sẽ chuyển sang "Đã huỷ" với mọi người.'),
                      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Thôi')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Huỷ việc'))],
                    ),
                  );
                  if (ok == true) _run(() => s.taskCancel(t.id), 'Đã huỷ việc');
                },
                icon: const Icon(Icons.block, size: 18),
                label: const Text('Huỷ việc'),
              ),
          ]),
        ],
        const SizedBox(height: 18),
        Divider(color: n.line),
        const SizedBox(height: 8),
        const Text('Hoạt động', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        for (final c in comments)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Avatar(s, s.userById(c['userId'] as int), size: 24),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: '${s.userById(c['userId'] as int).name} ', style: const TextStyle(fontWeight: FontWeight.w700)),
                  TextSpan(text: c['body'] as String? ?? '', style: c['kind'] == 'event' ? TextStyle(color: n.mut, fontStyle: FontStyle.italic) : null),
                  TextSpan(text: '  ${hhmm(DateTime.fromMillisecondsSinceEpoch(c['at'] as int))} ${DateTime.fromMillisecondsSinceEpoch(c['at'] as int).day}/${DateTime.fromMillisecondsSinceEpoch(c['at'] as int).month}', style: TextStyle(color: n.faint, fontSize: 12)),
                ]), style: const TextStyle(height: 1.4)),
              ),
            ]),
          ),
        const SizedBox(height: 8),
        TextField(
          controller: _comment,
          minLines: 1,
          maxLines: 4,
          decoration: InputDecoration(
            hintText: 'Viết bình luận…',
            suffixIcon: IconButton(
              tooltip: 'Gửi bình luận',
              icon: Icon(Icons.send_rounded, color: n.acc),
              onPressed: _busy
                  ? null
                  : () {
                      final b = _comment.text.trim();
                      if (b.isEmpty) return;
                      _comment.clear();
                      _run(() => s.taskComment(t.id, b));
                    },
            ),
          ),
        ),
      ]),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.text, this.color);
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: color.withValues(alpha: .14), borderRadius: BorderRadius.circular(8)),
        child: Text(text, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
      );
}

class _NoteDialog extends StatefulWidget {
  const _NoteDialog(this.title, this.hint, {this.required = false});
  final String title, hint;
  final bool required;
  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  final _c = TextEditingController();
  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: SizedBox(width: 420, child: TextField(controller: _c, autofocus: true, minLines: 2, maxLines: 6, decoration: InputDecoration(hintText: widget.hint), onChanged: (_) => setState(() {}))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Thôi')),
          FilledButton(onPressed: widget.required && _c.text.trim().length < 3 ? null : () => Navigator.pop(context, _c.text.trim()), child: const Text('Xác nhận')),
        ],
      );
}

/// Giao việc mới / sửa việc.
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
    final people = s.users.values.where((u) => !u.bot).toList()..sort((a, b) => a.name.compareTo(b.name));
    DropdownMenuItem<int> item(User u) => DropdownMenuItem(value: u.id, child: Text(u.id == s.myId ? '${u.name} (tôi)' : u.name, overflow: TextOverflow.ellipsis));
    return AlertDialog(
      title: Text(widget.task == null ? 'Giao việc' : 'Sửa việc'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(controller: _title, autofocus: true, decoration: const InputDecoration(labelText: 'Tên công việc')),
            const SizedBox(height: 12),
            TextField(controller: _desc, minLines: 3, maxLines: 8, decoration: const InputDecoration(labelText: 'Mô tả, yêu cầu')),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(initialValue: _assignee, isExpanded: true, decoration: const InputDecoration(labelText: 'Người làm'), items: people.map(item).toList(), onChanged: (v) => setState(() => _assignee = v ?? _assignee)),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(initialValue: _reviewer, isExpanded: true, decoration: const InputDecoration(labelText: 'Người duyệt'), items: people.map(item).toList(), onChanged: (v) => setState(() => _reviewer = v ?? _reviewer)),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48), alignment: Alignment.centerLeft),
                  onPressed: _pickDue,
                  icon: const Icon(Icons.event),
                  label: Text(_due == null ? 'Chọn hạn chót' : 'Hạn: ${dueText(_due!)}'),
                ),
              ),
              if (_due != null) IconButton(tooltip: 'Bỏ hạn chót', onPressed: () => setState(() => _due = null), icon: const Icon(Icons.close)),
              const SizedBox(width: 12),
              SizedBox(width: 100, child: TextField(controller: _points, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Điểm'))),
            ]),
            const SizedBox(height: 12),
            Text('Ưu tiên', style: TextStyle(color: n.mut, fontSize: 13)),
            const SizedBox(height: 6),
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: [for (final e in prio.entries) ButtonSegment(value: e.key, label: Text(e.value.$1))],
              selected: {_prio},
              onSelectionChanged: (v) => setState(() => _prio = v.first),
            ),
            if (s.plans.isNotEmpty) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<int?>(
                initialValue: _plan,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Thuộc kế hoạch (không bắt buộc)'),
                items: [const DropdownMenuItem<int?>(value: null, child: Text('Không')), for (final p in s.plans) DropdownMenuItem<int?>(value: p['id'] as int, child: Text(p['title'] as String? ?? '', overflow: TextOverflow.ellipsis))],
                onChanged: (v) => setState(() => _plan = v),
              ),
            ],
            if (_err != null) ...[const SizedBox(height: 12), Text(_err!, style: TextStyle(color: n.bad))],
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Thôi')),
        FilledButton(onPressed: _busy ? null : _save, child: Text(widget.task == null ? 'Giao việc' : 'Lưu')),
      ],
    );
  }
}
