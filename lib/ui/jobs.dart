import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart';

// ---------------------------------------------------------------- phần dùng chung cho Nhân sự và Tìm việc (people.dart dùng lại)

Color hrWarn(BuildContext c) => Theme.of(c).brightness == Brightness.dark ? const Color(0xFFF5B84A) : const Color(0xFFA35F00);
void hrToast(BuildContext c, String m, [int ms = 4000]) => ScaffoldMessenger.maybeOf(c)?.showSnackBar(
  SnackBar(
    content: Text(m),
    duration: Duration(milliseconds: ms),
  ),
);
String _p2(int n) => n.toString().padLeft(2, '0');

/// Ngày kiểu vi-VN: 5/12/2026.
String hrDate(int ms) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${t.day}/${t.month}/${t.year}';
}

/// Giờ + ngày kiểu vi-VN.
String hrWhen(int ms) => '${hhmm(DateTime.fromMillisecondsSinceEpoch(ms))} ${hrDate(ms)}';

/// yyyy-mm-dd -> dd/mm/yyyy (như dmy() của web).
String dmy(String? d) => d == null || d.isEmpty ? '' : d.split('-').reversed.join('/');

/// Chip trạng thái như .chip / .chip.good / .chip.warn / .chip.bad của web.
class HrChip extends StatelessWidget {
  const HrChip(this.text, {super.key, this.tone = ''});
  final String text;
  final String tone;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final c = switch (tone) {
      'good' => n.good,
      'bad' => n.bad,
      'warn' => hrWarn(context),
      _ => n.mut,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: c.withValues(alpha: .16), borderRadius: BorderRadius.circular(8)),
      child: Text(
        text,
        style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// Khung .panel của web.
Widget hrPanel(BuildContext context, {String? title, IconData? icon, Widget? trailing, required List<Widget> children}) {
  final n = context.neo;
  // Material (không phải hộp màu) để ô chọn / ListTile bên trong có hiệu ứng bấm
  return Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Material(
      color: n.side,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: n.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (icon != null) ...[Icon(icon, size: 18), const SizedBox(width: 8)],
                        Flexible(
                          child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                        ),
                      ],
                    ),
                    ?trailing,
                  ],
                ),
              ),
            ...children,
          ],
        ),
      ),
    ),
  );
}

/// Dòng .jrow: ảnh, tên + dòng phụ + lời nhắn, nút bên phải (điện thoại thì xuống dòng).
class HrRow extends StatelessWidget {
  const HrRow({super.key, required this.leading, required this.title, this.sub, this.note, this.actions = const [], this.divider = true});
  final Widget leading;
  final String title;
  final String? sub, note;
  final List<Widget> actions;
  final bool divider;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        if (sub != null && sub!.isNotEmpty) Text(sub!, style: TextStyle(color: n.mut, fontSize: 12.5)),
        if (note != null && note!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              note!,
              style: TextStyle(color: n.tx, fontStyle: FontStyle.italic, fontSize: 13),
            ),
          ),
      ],
    );
    final acts = Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: actions);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: divider ? Border(top: BorderSide(color: n.line)) : null,
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final narrow = c.maxWidth < 560;
          final row = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              leading,
              const SizedBox(width: 12),
              Expanded(child: text),
              if (!narrow && actions.isNotEmpty) ...[const SizedBox(width: 10), acts],
            ],
          );
          if (!narrow || actions.isEmpty) return row;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              row,
              const SizedBox(height: 8),
              Padding(padding: const EdgeInsets.only(left: 52), child: acts),
            ],
          );
        },
      ),
    );
  }
}

/// List the rows with a hairline between them (the first one has none).
List<Widget> hrRows(List<HrRow Function(bool first)> rows) => [for (var i = 0; i < rows.length; i++) rows[i](i == 0)];

/// Đầu trang: biểu tượng, tiêu đề, dòng mô tả (giống header.top của web và các mục đã làm).
class HrHeader extends StatelessWidget {
  const HrHeader(this.icon, this.title, this.sub, {super.key, this.beta = false, required this.pad});
  final IconData icon;
  final String title, sub;
  final bool beta;
  final double pad;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Padding(
      padding: EdgeInsets.fromLTRB(pad, 16, pad, 4),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: n.acc.withValues(alpha: .14), borderRadius: BorderRadius.circular(11)),
            child: Icon(icon, color: n.acc, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: title),
                      if (beta)
                        WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: Container(
                            margin: const EdgeInsets.only(left: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(color: n.acc.withValues(alpha: .16), borderRadius: BorderRadius.circular(6)),
                            child: Text(
                              'Beta',
                              style: TextStyle(color: n.acct, fontSize: 11, fontWeight: FontWeight.w800),
                            ),
                          ),
                        ),
                    ],
                  ),
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                ),
                Text(sub, style: TextStyle(color: n.mut, fontSize: 13)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Thanh thẻ .att-tabs.
class HrTabs extends StatelessWidget {
  const HrTabs(this.tabs, this.on, this.onTap, {super.key, required this.pad, this.badges = const {}});
  final List<(String, String, IconData)> tabs;
  final String on;
  final void Function(String) onTap;
  final double pad;
  final Map<String, int> badges;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: pad - 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: n.line)),
      ),
      child: Wrap(
        children: [
          for (final t in tabs)
            Semantics(
              selected: on == t.$1,
              button: true,
              child: InkWell(
                onTap: () => onTap(t.$1),
                child: Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: on == t.$1 ? n.acc : Colors.transparent, width: 2)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(t.$3, size: 16, color: on == t.$1 ? n.tx : n.mut),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          t.$2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: FontWeight.w600, color: on == t.$1 ? n.tx : n.mut),
                        ),
                      ),
                      if ((badges[t.$1] ?? 0) > 0) ...[const SizedBox(width: 6), Badge(label: Text('${badges[t.$1]}'))],
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Một ô trong biểu mẫu. kind: text, money, num, select, date, time, color.
class HrField {
  const HrField(this.key, this.label, {this.kind = 'text', this.value = '', this.options, this.optionsOf, this.hint, this.max, this.lines = 1, this.half = false, this.required = false});
  final String key, label, kind, value;
  final Map<String, String>? options;
  final Map<String, String> Function(Map<String, String> v)? optionsOf; // lựa chọn đổi theo ô khác (chức vụ theo phòng ban)
  final String? hint;
  final int? max;
  final int lines;
  final bool half, required;
}

/// Hộp thoại biểu mẫu: lưu thì gọi [submit]; lỗi máy chủ hiện ngay trong hộp (như submitting() của web).
class HrFormDialog extends StatefulWidget {
  const HrFormDialog({super.key, required this.title, required this.fields, required this.submit, this.ok = 'Lưu', this.note});
  final String title, ok;
  final String? note;
  final List<HrField> fields;
  final Future<void> Function(Map<String, String> v) submit;
  @override
  State<HrFormDialog> createState() => _HrFormDialogState();
}

class _HrFormDialogState extends State<HrFormDialog> {
  late final Map<String, String> _v = {for (final f in widget.fields) f.key: f.value};
  late final Map<String, TextEditingController> _c = {
    for (final f in widget.fields)
      if (['text', 'money', 'num'].contains(f.kind)) f.key: TextEditingController(text: f.kind == 'money' ? _money(f.value) : f.value),
  };
  String? _err;
  bool _busy = false;

  static String _money(String s) {
    final d = s.replaceAll(RegExp(r'\D'), '').replaceFirst(RegExp(r'^0+(?=\d)'), '');
    if (d.isEmpty || d == '0') return '';
    final b = StringBuffer();
    for (var i = 0; i < d.length; i++) {
      if (i > 0 && (d.length - i) % 3 == 0) b.write('.');
      b.write(d[i]);
    }
    return b.toString();
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    for (final e in _c.entries) {
      _v[e.key] = e.value.text.trim();
    }
    final miss = widget.fields.where((f) => f.required && (_v[f.key] ?? '').isEmpty).firstOrNull;
    if (miss != null) return setState(() => _err = 'Nhập ${miss.label.toLowerCase()}');
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      await widget.submit(_v);
      if (mounted) Navigator.pop(context, true);
    } on ApiError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(HrField f) {
    final n = context.neo;
    final deco = InputDecoration(labelText: f.label, hintText: f.hint);
    switch (f.kind) {
      case 'select':
        final opts = f.optionsOf?.call(_v) ?? f.options!;
        if (!opts.containsKey(_v[f.key])) _v[f.key] = opts.keys.isEmpty ? '' : opts.keys.last; // như posOptions(): mặc định Nhân viên / Thành viên BLĐ
        return DropdownButtonFormField<String>(
          key: ValueKey('${f.key}:${opts.keys.join()}'),
          initialValue: _v[f.key],
          isExpanded: true,
          decoration: deco,
          items: [
            for (final e in opts.entries)
              DropdownMenuItem(
                value: e.key,
                child: Text(e.value, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (x) => setState(() => _v[f.key] = x ?? ''),
        );
      case 'date' || 'time':
        final v = _v[f.key] ?? '';
        return InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () async {
            if (f.kind == 'date') {
              final init = DateTime.tryParse(v) ?? DateTime.now();
              final d = await showDatePicker(context: context, initialDate: init, firstDate: DateTime(1940), lastDate: DateTime(2100));
              if (d != null) setState(() => _v[f.key] = '${d.year}-${_p2(d.month)}-${_p2(d.day)}');
            } else {
              final p = v.split(':');
              final t = await showTimePicker(
                context: context,
                initialTime: TimeOfDay(hour: int.tryParse(p.first) ?? 8, minute: p.length > 1 ? int.tryParse(p[1]) ?? 0 : 0),
              );
              if (t != null) setState(() => _v[f.key] = '${_p2(t.hour)}:${_p2(t.minute)}');
            }
          },
          child: InputDecorator(
            decoration: deco.copyWith(
              suffixIcon: v.isNotEmpty && f.kind == 'date' && !f.required
                  ? IconButton(tooltip: 'Xoá ngày', icon: const Icon(Icons.close, size: 18), onPressed: () => setState(() => _v[f.key] = ''))
                  : Icon(f.kind == 'date' ? Icons.event : Icons.schedule, size: 18),
            ),
            child: Text(v.isEmpty ? 'Chưa ghi' : (f.kind == 'date' ? dmy(v) : v), style: TextStyle(color: v.isEmpty ? n.faint : n.tx)),
          ),
        );
      case 'color':
        const presets = ['#D0313A', '#E0884F', '#C9A227', '#11845A', '#14A38B', '#2F6BFF', '#8E44AD', '#D6409F', '#64748B'];
        final cur = (_v[f.key] ?? '').toUpperCase();
        return InputDecorator(
          decoration: deco,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final h in {...presets, if (RegExp(r'^#[0-9A-F]{6}$').hasMatch(cur)) cur})
                Semantics(
                  label: 'Màu $h',
                  selected: h == cur,
                  button: true,
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => setState(() => _v[f.key] = h),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: Color(int.parse('FF${h.substring(1)}', radix: 16)),
                        shape: BoxShape.circle,
                        border: Border.all(color: h == cur ? n.tx : Colors.transparent, width: 2.5),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      default:
        final c = _c[f.key]!;
        return TextField(
          controller: c,
          maxLength: f.max,
          minLines: f.lines,
          maxLines: f.lines == 1 ? 1 : f.lines + 4,
          keyboardType: f.kind == 'text' ? (f.lines > 1 ? TextInputType.multiline : null) : const TextInputType.numberWithOptions(decimal: true),
          decoration: deco.copyWith(counterText: ''),
          onChanged: f.kind == 'money'
              ? (s) {
                  final m = _money(s);
                  if (m != s) {
                    c.value = TextEditingValue(
                      text: m,
                      selection: TextSelection.collapsed(offset: m.length),
                    );
                  }
                }
              : null,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: LayoutBuilder(
            builder: (context, c) {
              final half = c.maxWidth >= 440 ? (c.maxWidth - 12) / 2 : c.maxWidth;
              return Wrap(
                spacing: 12,
                runSpacing: 14,
                children: [
                  for (final f in widget.fields) SizedBox(width: f.half ? half : c.maxWidth, child: _field(f)),
                  if (widget.note != null) Text(widget.note!, style: TextStyle(color: n.mut, fontSize: 13)),
                  if (_err != null) Text(_err!, style: TextStyle(color: n.bad)),
                ],
              );
            },
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Thôi')),
        FilledButton(onPressed: _busy ? null : _save, child: Text(widget.ok)),
      ],
    );
  }
}

/// Ảnh công ty (coFace của web): ảnh, không có thì chữ cái đầu.
Widget coFace(Store s, Map c, double size) => Avatar(s, User({'id': c['id'] ?? 0, 'name': c['name'] ?? '', 'avatar': c['avatar']}), size: size);

Widget _verified(BuildContext context, Map c) => c['badge'] == null
    ? const SizedBox.shrink()
    : Tooltip(
        message: '${c['badgeName'] ?? 'Đã xác minh'}',
        child: Icon(Icons.verified, size: 15, color: context.neo.acc),
      );

// ---------------------------------------------------------------- Tìm việc / Tuyển NV, CTV (Beta)

const _ast = {'new': ('Đã gửi', ''), 'seen': ('Công ty đã xem', 'warn'), 'accepted': ('Được nhận', 'good'), 'rejected': ('Chưa phù hợp', 'bad')};

/// Mục Tìm việc: việc đang tuyển (tìm, lọc loại), đơn ứng tuyển của tôi, tin tuyển của công ty mình (Nhân sự / Ban lãnh đạo).
class JobsPage extends StatefulWidget {
  const JobsPage(this.store, {super.key});
  final Store store;
  @override
  State<JobsPage> createState() => _JobsPageState();
}

class _JobsPageState extends State<JobsPage> {
  Store get s => widget.store;
  String _tab = 'list', _kind = '';
  final _q = TextEditingController();
  Map<String, dynamic>? _d;
  String? _err;
  StreamSubscription? _sub;

  @override
  void initState() {
    super.initState();
    _sub = s.events.listen((m) {
      if (m['type'] == 'job-decided' && mounted) {
        final t = '${m['title'] ?? ''}';
        hrToast(context, m['accepted'] == true ? '${m['company'] ?? 'Công ty'} nhận hồ sơ $t' : 'Kết quả ứng tuyển $t: chưa phù hợp', 6000);
        _load();
      }
    });
    _load();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final d = (await s.api.get('/api/jobs?kind=${Uri.encodeQueryComponent(_kind)}&q=${Uri.encodeQueryComponent(_q.text.trim())}') as Map).cast<String, dynamic>();
      _d = d;
      _err = null;
      if (_tab == 'mine-co' && d['canPost'] != true) _tab = 'list';
    } on ApiError catch (e) {
      _err = e.message;
    }
    if (mounted) setState(() {});
  }

  Future<void> _open(Map j) async {
    final ok = await showDialog<bool>(context: context, builder: (_) => _JobDetail(s, j));
    if (ok == true && mounted) {
      hrToast(context, 'Đã gửi hồ sơ ứng tuyển');
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final d = _d;
    return LayoutBuilder(
      builder: (context, c) {
        final pad = c.maxWidth >= 760 ? 24.0 : 14.0;
        final apps = d == null ? const <Map>[] : (d['myApps'] as List).cast<Map>();
        final tabs = [
          ('list', 'Việc đang tuyển', Icons.search),
          ('apps', 'Đơn ứng tuyển của tôi${apps.isNotEmpty ? ' · ${apps.length}' : ''}', Icons.send_outlined),
          if (d?['canPost'] == true) ('mine-co', 'Tin tuyển của ${d!['myCompany']}', Icons.work_outline),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            HrHeader(Icons.work_outline, 'Tìm việc · Tuyển NV, CTV', 'Việc làm và cộng tác viên từ các công ty trên NeoBusiness', beta: true, pad: pad),
            HrTabs(tabs, _tab, (t) {
              setState(() => _tab = t);
              if (t != 'mine-co') _load();
            }, pad: pad),
            Expanded(
              child: _tab == 'mine-co'
                  ? HrJobs(s, pad: pad)
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        padding: EdgeInsets.fromLTRB(pad, 18, pad, 40),
                        children: [
                          if (_err != null) Text(_err!, style: TextStyle(color: n.bad)),
                          if (d == null && _err == null) Text('Đang tải…', style: TextStyle(color: n.mut)),
                          if (d != null && _tab == 'apps')
                            hrPanel(
                              context,
                              children: [
                                if (apps.isEmpty) Text('Bạn chưa ứng tuyển vị trí nào.', style: TextStyle(color: n.mut)),
                                ...hrRows([
                                  for (final a in apps)
                                    (first) => HrRow(
                                      divider: !first,
                                      leading: CircleAvatar(
                                        radius: 20,
                                        backgroundColor: n.card2,
                                        child: Icon(Icons.work_outline, size: 18, color: n.mut),
                                      ),
                                      title: '${a['title']}',
                                      sub: '${a['company'] ?? ''} · ${hrDate(a['createdAt'] as int)}',
                                      actions: [HrChip((_ast[a['status']] ?? _ast['new']!).$1, tone: (_ast[a['status']] ?? _ast['new']!).$2)],
                                    ),
                                ]),
                              ],
                            ),
                          if (d != null && _tab == 'list') ..._list(d),
                        ],
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }

  List<Widget> _list(Map d) {
    final n = context.neo;
    final kinds = (d['kinds'] as Map).cast<String, String>();
    final jobs = (d['jobs'] as List).cast<Map>();
    return [
      Wrap(
        spacing: 10,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 220, maxWidth: 420),
            child: TextField(
              controller: _q,
              decoration: const InputDecoration(hintText: 'Tìm vị trí, công ty, nơi làm việc…', prefixIcon: Icon(Icons.search)),
              onSubmitted: (_) => _load(),
            ),
          ),
          SizedBox(
            width: 230,
            child: DropdownButtonFormField<String>(
              initialValue: _kind,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Loại việc'),
              items: [
                const DropdownMenuItem(value: '', child: Text('Mọi loại việc')),
                for (final e in kinds.entries)
                  DropdownMenuItem(
                    value: e.key,
                    child: Text(e.value, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) => _kind = v ?? '',
            ),
          ),
          OutlinedButton.icon(onPressed: _load, icon: const Icon(Icons.search, size: 18), label: const Text('Tìm')),
        ],
      ),
      const SizedBox(height: 16),
      if (jobs.isEmpty) Text('Chưa có tin tuyển dụng phù hợp. Quay lại sau nhé, mục này đang được phát triển.', style: TextStyle(color: n.mut)),
      for (final j in jobs)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Material(
            color: n.card,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => _open(j),
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: n.line),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    coFace(s, j['company'] as Map, 44),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${j['title']}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  '${(j['company'] as Map)['name']}',
                                  style: TextStyle(color: n.mut, fontSize: 13.5),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 4),
                              _verified(context, j['company'] as Map),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 10,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              HrChip('${j['kindName']}'),
                              if ('${j['location']}'.isNotEmpty) _meta(Icons.place_outlined, '${j['location']}'),
                              if ('${j['salary']}'.isNotEmpty) _meta(Icons.payments_outlined, '${j['salary']}'),
                              Text(hrDate(j['updatedAt'] as int), style: TextStyle(color: n.faint, fontSize: 12.5)),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (j['applied'] != null) ...[const SizedBox(width: 8), HrChip((_ast[j['applied']] ?? _ast['new']!).$1, tone: (_ast[j['applied']] ?? _ast['new']!).$2)],
                  ],
                ),
              ),
            ),
          ),
        ),
    ];
  }

  Widget _meta(IconData i, String t) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(i, size: 14, color: context.neo.mut),
      const SizedBox(width: 3),
      Text(t, style: TextStyle(color: context.neo.mut, fontSize: 12.5)),
    ],
  );
}

/// Chi tiết tin + biểu mẫu ứng tuyển. Trả về true khi đã gửi.
class _JobDetail extends StatefulWidget {
  const _JobDetail(this.s, this.j);
  final Store s;
  final Map j;
  @override
  State<_JobDetail> createState() => _JobDetailState();
}

class _JobDetailState extends State<_JobDetail> {
  final _note = TextEditingController(), _phone = TextEditingController();
  String? _err;
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _apply() async {
    setState(() => _busy = true);
    try {
      await widget.s.api.post('/api/jobs/${widget.j['id']}/apply', {'note': _note.text, 'phone': _phone.text});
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
    final j = widget.j;
    final c = j['company'] as Map;
    final applied = j['applied'] != null;
    return AlertDialog(
      title: Text('${j['title']}'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  coFace(widget.s, c, 56),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text('${c['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                            ),
                            const SizedBox(width: 4),
                            _verified(context, c),
                          ],
                        ),
                        Text([j['kindName'], j['location'], j['salary']].where((x) => '${x ?? ''}'.isNotEmpty).join(' · '), style: TextStyle(color: n.mut)),
                      ],
                    ),
                  ),
                ],
              ),
              if ('${j['description']}'.isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(10)),
                  child: SelectableText('${j['description']}', style: const TextStyle(height: 1.45)),
                ),
              ],
              const SizedBox(height: 14),
              if (applied)
                Text('Bạn đã ứng tuyển vị trí này. Theo dõi ở tab Đơn ứng tuyển của tôi.', style: TextStyle(color: n.mut))
              else ...[
                TextField(
                  controller: _note,
                  minLines: 4,
                  maxLines: 8,
                  maxLength: 1500,
                  decoration: const InputDecoration(labelText: 'Giới thiệu ngắn về bạn', hintText: 'Kinh nghiệm, thời gian có thể làm, link hồ sơ…', counterText: ''),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _phone,
                  maxLength: 30,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Số điện thoại (không bắt buộc)', counterText: ''),
                ),
                const SizedBox(height: 10),
                Text('Công ty thấy tên, email, ảnh và giới thiệu trong hồ sơ của bạn cùng lời nhắn này.', style: TextStyle(color: n.mut, fontSize: 13)),
              ],
              if (_err != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(_err!, style: TextStyle(color: n.bad)),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(applied ? 'Đóng' : 'Thôi')),
        if (!applied) FilledButton.icon(onPressed: _busy ? null : _apply, icon: const Icon(Icons.send, size: 18), label: const Text('Ứng tuyển')),
      ],
    );
  }
}

// ---------------------------------------------------------------- tin tuyển của công ty mình + ứng viên (Nhân sự / Ban lãnh đạo)

const _as = {'new': ('Mới', 'warn'), 'seen': ('Đã xem', ''), 'accepted': ('Đã nhận', 'good'), 'rejected': ('Từ chối', 'bad')};

/// Thẻ "Tuyển dụng" trong Nhân sự và "Tin tuyển của công ty" trong Tìm việc (drawHrJobs của web).
class HrJobs extends StatefulWidget {
  const HrJobs(this.s, {super.key, required this.pad});
  final Store s;
  final double pad;
  @override
  State<HrJobs> createState() => _HrJobsState();
}

class _HrJobsState extends State<HrJobs> {
  Store get s => widget.s;
  Map<String, dynamic>? _d;
  String? _err;
  StreamSubscription? _sub;

  @override
  void initState() {
    super.initState();
    _sub = s.events.listen((m) {
      if (m['type'] == 'job-apply' && mounted) {
        hrToast(context, '${m['name']} ứng tuyển ${m['title']}', 5000);
        _load();
      }
    });
    _load();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      _d = (await s.api.get('/api/hr/jobs') as Map).cast<String, dynamic>();
      _err = null;
    } on ApiError catch (e) {
      _err = e.message;
    }
    if (mounted) setState(() {});
  }

  Future<void> _call(String path, Map<String, dynamic> body, [String? ok, int ms = 4000]) async {
    try {
      await s.api.post(path, body);
      if (ok != null && mounted) hrToast(context, ok, ms);
      _load();
    } on ApiError catch (e) {
      if (mounted) hrToast(context, e.message);
    }
  }

  Future<void> _edit(Map? j) async {
    final kinds = ((_d?['kinds'] ?? {}) as Map).cast<String, String>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => HrFormDialog(
        title: j == null ? 'Đăng tin tuyển dụng' : 'Sửa tin tuyển dụng',
        ok: j == null ? 'Đăng tin' : 'Lưu',
        fields: [
          HrField('title', 'Vị trí cần tuyển', value: '${j?['title'] ?? ''}', max: 120, required: true, hint: 'Ví dụ: Nhân viên kinh doanh, CTV viết bài'),
          HrField('kind', 'Loại việc', kind: 'select', value: '${j?['kind'] ?? kinds.keys.first}', options: kinds, half: true),
          HrField('location', 'Nơi làm việc', value: '${j?['location'] ?? ''}', max: 120, half: true, hint: 'Hà Nội / Từ xa'),
          HrField('salary', 'Mức lương / thù lao', value: '${j?['salary'] ?? ''}', max: 80, hint: '10–15 triệu, thoả thuận…'),
          HrField('description', 'Mô tả công việc, yêu cầu, quyền lợi', value: '${j?['description'] ?? ''}', max: 4000, lines: 8),
        ],
        submit: (v) => s.api.post(j == null ? '/api/hr/jobs' : '/api/hr/jobs/${j['id']}', v),
      ),
    );
    if (ok == true && mounted) {
      hrToast(context, j == null ? 'Đã đăng tin tuyển dụng' : 'Đã lưu tin');
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final jobs = ((_d?['jobs'] ?? []) as List).cast<Map>();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: EdgeInsets.fromLTRB(widget.pad, 18, widget.pad, 40),
        children: [
          if (_err != null) Text(_err!, style: TextStyle(color: n.bad)),
          if (_d == null && _err == null) Text('Đang tải…', style: TextStyle(color: n.mut)),
          if (_d != null) ...[
            hrPanel(
              context,
              title: 'Tin tuyển dụng của công ty',
              trailing: FilledButton.icon(onPressed: () => _edit(null), icon: const Icon(Icons.add, size: 18), label: const Text('Đăng tin')),
              children: [
                Text(
                  'Tin hiện công khai ở mục Tìm việc cho mọi người dùng NeoBusiness. Ứng viên được nhận sẽ chuyển sang tab Chờ duyệt của Nhân sự để xếp phòng ban.',
                  style: TextStyle(color: n.mut, fontSize: 13),
                ),
              ],
            ),
            for (final j in jobs) _job(j),
          ],
        ],
      ),
    );
  }

  Widget _job(Map j) {
    final n = context.neo;
    final open = j['status'] == 'open';
    final apps = (j['applicants'] as List).cast<Map>();
    return Opacity(
      opacity: open ? 1 : .7,
      child: hrPanel(
        context,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 200),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text('${j['title']}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                        open ? const HrChip('Đang tuyển', tone: 'good') : const HrChip('Đã đóng'),
                      ],
                    ),
                    Text([j['kindName'], j['location'], j['salary']].where((x) => '${x ?? ''}'.isNotEmpty).join(' · '), style: TextStyle(color: n.mut)),
                  ],
                ),
              ),
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton.icon(onPressed: () => _edit(j), icon: const Icon(Icons.edit_outlined, size: 16), label: const Text('Sửa')),
                  OutlinedButton(onPressed: () => _call('/api/hr/jobs/${j['id']}', {'status': open ? 'closed' : 'open'}), child: Text(open ? 'Đóng tin' : 'Mở lại')),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Ứng viên · ${apps.length}',
            style: TextStyle(fontWeight: FontWeight.w700, color: n.mut, fontSize: 13),
          ),
          const SizedBox(height: 4),
          if (apps.isEmpty) Text('Chưa có ai ứng tuyển.', style: TextStyle(color: n.mut)),
          ...hrRows([
            for (final a in apps)
              (first) {
                final u = (a['user'] as Map).cast<String, dynamic>();
                final st = _as[a['status']] ?? _as['new']!;
                return HrRow(
                  divider: !first,
                  leading: Avatar(s, User(u), size: 38),
                  title: '${u['name']}',
                  sub: [u['email'], a['phone'], hrDate(a['createdAt'] as int)].where((x) => '${x ?? ''}'.isNotEmpty).join(' · '),
                  note: '${a['note'] ?? ''}',
                  actions: [
                    HrChip(st.$1, tone: st.$2),
                    if (a['member'] == true)
                      Text('Đã là nhân viên', style: TextStyle(color: n.faint))
                    else if (a['status'] != 'accepted') ...[
                      FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: n.good, minimumSize: const Size(0, 36)),
                        onPressed: () => _call('/api/hr/applications/${a['id']}', {'status': 'accepted'}, 'Đã nhận ứng viên. Xếp phòng ban ở tab Chờ duyệt.', 5000),
                        child: const Text('Nhận'),
                      ),
                      OutlinedButton(onPressed: () => _call('/api/hr/applications/${a['id']}', {'status': 'rejected'}, 'Đã từ chối'), child: const Text('Từ chối')),
                    ],
                  ],
                );
              },
          ]),
        ],
      ),
    );
  }
}
