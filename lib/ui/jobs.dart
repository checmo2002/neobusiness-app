import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart';
import 'daily_kit.dart';
import 'icons.dart';

// ---------------------------------------------------------------- phần dùng chung cho Nhân sự và Tìm việc (people.dart dùng lại)
// Vẽ theo lớp CSS của web (.top, .att-tabs, .panel, .jrow, .chip) bằng bộ mảnh daily_kit.dart.

Color hrWarn(BuildContext c) => warnOf(c);
/// Câu báo .toast của web: viên giữa đáy, rộng theo chữ, nền --tx chữ --bg (giống VoiceToasts._snack).
void hrToast(BuildContext c, String m, [int ms = 4000]) {
  final n = c.neo;
  ScaffoldMessenger.maybeOf(c)?.showSnackBar(
    SnackBar(
      backgroundColor: Colors.transparent,
      elevation: 0,
      padding: EdgeInsets.zero,
      duration: Duration(milliseconds: ms),
      content: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          decoration: BoxDecoration(color: n.tx, borderRadius: BorderRadius.circular(12), boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 24, offset: Offset(0, 8))]),
          child: Text(m, style: TextStyle(color: n.bg, fontSize: 14, fontWeight: FontWeight.w600)),
        ),
      ),
    ),
  );
}
String _p2(int n) => n.toString().padLeft(2, '0');

/// Biểu tượng: tên biểu tượng web (String, vẽ bằng NeoIcon) hoặc IconData cũ.
Widget hrIcon(Object? i, double size, Color color) => switch (i) {
  final String name => NeoIcon(name, size: size, color: color),
  final IconData d => Icon(d, size: size, color: color),
  _ => const SizedBox.shrink(),
};

/// Ngày kiểu vi-VN: 5/12/2026.
String hrDate(int ms) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${t.day}/${t.month}/${t.year}';
}

/// Giờ + ngày kiểu vi-VN (toLocaleString('vi-VN'): 09:40:21 5/12/2026).
String hrWhen(int ms) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${hhmm(t)}:${_p2(t.second)} ${hrDate(ms)}';
}

/// yyyy-mm-dd -> dd/mm/yyyy (như dmy() của web).
String dmy(String? d) => d == null || d.isEmpty ? '' : d.split('-').reversed.join('/');

/// Chip trạng thái như .chip / .chip.good / .chip.warn / .chip.bad của web.
class HrChip extends StatelessWidget {
  const HrChip(this.text, {super.key, this.tone = ''});
  final String text;
  final String tone;
  @override
  Widget build(BuildContext context) => FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: WChip(text, tone: tone.isEmpty ? null : tone));
}

/// Khung .panel của web (nền --card, viền, bo 14, đệm 20, h2 17px). [gap]: khoảng cách tới khung sau.
Widget hrPanel(BuildContext context, {String? title, Object? icon, Widget? trailing, required List<Widget> children, double gap = 16, double titleGap = 4}) {
  final n = context.neo;
  return Padding(
    padding: EdgeInsets.only(bottom: gap),
    child: WPanel(
      titleGap: trailing != null ? 0 : titleGap,
      titleWidget: title == null
          ? null
          : Row(
              children: [
                if (icon != null) ...[hrIcon(icon, 18, n.tx), const SizedBox(width: 8)],
                Flexible(
                  child: Text(title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: n.tx, height: 1.3)),
                ),
              ],
            ),
      trailing: trailing == null ? null : Padding(padding: const EdgeInsets.only(left: 10), child: trailing),
      children: children,
    ),
  );
}

/// Dòng .jrow: ảnh, tên + dòng phụ + lời nhắn (.jt / .jn), nút bên phải (hẹp thì xuống dòng).
class HrRow extends StatelessWidget {
  const HrRow({super.key, required this.leading, required this.title, this.sub, this.note, this.actions = const [], this.divider = true, this.subIcon});
  final Widget leading;
  final String title;
  final String? sub, note;
  final String? subIcon;
  final List<Widget> actions;
  final bool divider;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: n.tx, height: 1.35)),
        if (sub != null && sub!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text.rich(
              TextSpan(
                children: [
                  if (subIcon != null) ...[WidgetSpan(alignment: PlaceholderAlignment.middle, child: NeoIcon(subIcon!, size: 12, color: n.mut)), const TextSpan(text: ' ')],
                  TextSpan(text: sub),
                ],
              ),
              style: TextStyle(color: n.mut, fontSize: 12.5, height: 1.35),
            ),
          ),
        if (note != null && note!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(note!, style: TextStyle(color: n.tx, fontSize: 13.5, height: 1.35)),
          ),
      ],
    );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(border: divider ? Border(top: BorderSide(color: n.line)) : null),
      child: LayoutBuilder(
        builder: (context, c) {
          final narrow = c.maxWidth < 520;
          final acts = [
            for (final a in actions) ...[const SizedBox(width: 12), a],
          ];
          final row = Row(
            children: [
              leading,
              const SizedBox(width: 12),
              Expanded(child: text),
              if (!narrow) ...acts,
            ],
          );
          if (!narrow || actions.isEmpty) return row;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              row,
              const SizedBox(height: 10),
              Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: actions),
            ],
          );
        },
      ),
    );
  }
}

/// List the rows with a hairline between them (the first one has none).
List<Widget> hrRows(List<HrRow Function(bool first)> rows) => [for (var i = 0; i < rows.length; i++) rows[i](i == 0)];

/// Nhãn .beta (vàng nhạt) cạnh tiêu đề.
class BetaTag extends StatelessWidget {
  const BetaTag({super.key});
  @override
  Widget build(BuildContext context) {
    final w = warnOf(context);
    return Container(
      margin: const EdgeInsets.only(left: 6),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(color: w.withValues(alpha: .22), borderRadius: BorderRadius.circular(6)),
      child: Text('Beta', style: TextStyle(color: w, fontSize: 10.5, fontWeight: FontWeight.w700, letterSpacing: .2, height: 1.3)),
    );
  }
}

/// Đầu trang header.top: .vh-ic, tiêu đề 18px, dòng phụ 13px, nút bên phải và nút sáng/tối.
/// Có [store] thì vẽ đủ như web (viền dưới + nút sáng/tối); không có thì chỉ khối tiêu đề (để lồng trong hàng khác).
class HrHeader extends StatelessWidget {
  const HrHeader(this.icon, this.title, this.sub, {super.key, this.beta = false, required this.pad, this.store, this.actions = const []});
  final Object? icon; // tên biểu tượng web hoặc IconData; null: không có ô .vh-ic (Quản trị, Cài đặt công ty)
  final String title, sub;
  final bool beta;
  final double pad;
  final Store? store;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final phone = isPhone(context);
    final full = store != null;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final head = Row(
      children: [
        if (icon != null) ...[
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: mix(n.good, .16, n.card2), borderRadius: BorderRadius.circular(11)),
            child: hrIcon(icon, 20, n.good),
          ),
          SizedBox(width: phone ? 6 : 12),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(title, maxLines: phone ? 2 : 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: phone ? 17 : 18, fontWeight: FontWeight.w700, color: n.tx, height: 1.3)),
                  ),
                  if (beta) const BetaTag(),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(sub, maxLines: phone ? 1 : 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: n.mut, height: 1.3)),
              ),
            ],
          ),
        ),
        for (final a in actions) ...[SizedBox(width: phone ? 6 : 12), phone ? ConstrainedBox(constraints: const BoxConstraints(maxWidth: 170), child: a) : a], // điện thoại: nút dài thì cắt chữ thay vì tràn (.top xuống dòng ở web)
        if (full) ...[
          SizedBox(width: phone ? 6 : 12),
          Btn(null, icon: dark ? 'sun' : 'moon', iconSize: 18, square: true, tip: 'Đổi chế độ sáng / tối', onTap: () => store!.toggleTheme(dark)),
        ],
      ],
    );
    if (!full) return Padding(padding: EdgeInsets.fromLTRB(pad, 14, pad, 14), child: head);
    return Container(
      constraints: BoxConstraints(minHeight: phone ? 64 : 0),
      padding: phone ? const EdgeInsets.fromLTRB(58, 12, 12, 12) : const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: n.line))),
      child: head,
    );
  }
}

/// Thanh thẻ nav.att-tabs (cao 40, chữ 14/600, gạch chân đỏ, đệm 10 24 0).
class HrTabs extends StatelessWidget {
  const HrTabs(this.tabs, this.on, this.onTap, {super.key, required this.pad, this.badges = const {}});
  final List<(String, String, Object)> tabs; // khoá, nhãn, biểu tượng (tên web hoặc IconData)
  final String on;
  final void Function(String) onTap;
  final double pad;
  final Map<String, int> badges;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final phone = isPhone(context);
    return Container(
      width: double.infinity,
      padding: phone ? const EdgeInsets.fromLTRB(10, 6, 10, 0) : const EdgeInsets.fromLTRB(24, 10, 24, 0),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: n.line))),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final t in tabs) ...[
              if (t != tabs.first) const SizedBox(width: 4),
              Semantics(
                selected: on == t.$1,
                button: true,
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () => onTap(t.$1),
                    child: Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        border: Border(bottom: BorderSide(color: on == t.$1 ? n.acc : Colors.transparent, width: 2)),
                      ),
                      child: Row(
                        children: [
                          hrIcon(t.$3, 16, on == t.$1 ? n.tx : n.mut),
                          const SizedBox(width: 7),
                          Text(t.$2, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: on == t.$1 ? n.tx : n.mut)),
                          if ((badges[t.$1] ?? 0) > 0) ...[const SizedBox(width: 9), Text('${badges[t.$1]}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: on == t.$1 ? n.tx : n.mut))], // .att-tab .unread: chữ thường, không có viên đỏ
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Ô nhập .input của web: cao 44, bo 10, viền --line, nền --bg, chữ 16.
InputDecoration hrInput(BuildContext c, {String? hint, Widget? suffix, Widget? prefix}) {
  final n = c.neo;
  OutlineInputBorder b(Color col) => OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: col));
  return InputDecoration(
    hintText: hint,
    isDense: true,
    filled: true,
    fillColor: n.bg,
    counterText: '',
    hintStyle: TextStyle(color: n.faint, fontSize: 16),
    suffixIcon: suffix,
    prefixIcon: prefix,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    border: b(n.line),
    enabledBorder: b(n.line),
    focusedBorder: b(n.tx.withValues(alpha: .45)),
  );
}

const hrInputText = TextStyle(fontSize: 16, height: 1.25);

/// label.field: nhãn 13/700 --mut cách ô 7px.
Widget hrField(BuildContext c, String label, Widget child) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  mainAxisSize: MainAxisSize.min,
  children: [
    Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.neo.mut)),
    const SizedBox(height: 7),
    child,
  ],
);

/// select.input của web: cao [height] (44; .fl>select 42), bo 10, viền --line, nền --bg, mũi tên xuống.
class HrSelect extends StatelessWidget {
  const HrSelect(this.value, this.options, this.onChanged, {super.key, this.height = 44, this.fontSize = 16, this.radius = 10, this.padLeft = 14});
  final String value;
  final Map<String, String> options;
  final ValueChanged<String> onChanged;
  final double height, fontSize, radius, padLeft;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Container(
      height: height,
      padding: EdgeInsets.only(left: padLeft, right: 10),
      decoration: BoxDecoration(color: n.bg, borderRadius: BorderRadius.circular(radius), border: Border.all(color: n.line)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          key: ValueKey(options.keys.join('|')),
          value: options.containsKey(value) ? value : options.keys.firstOrNull,
          isExpanded: true,
          isDense: true,
          dropdownColor: n.card,
          borderRadius: BorderRadius.circular(10),
          icon: NeoIcon('chevD', size: 16, color: n.tx),
          style: TextStyle(fontSize: fontSize, height: 1.25, color: n.tx, fontFamily: 'BeVietnamPro'),
          items: [
            for (final e in options.entries)
              DropdownMenuItem(
                value: e.key,
                child: Text(e.value, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) => onChanged(v ?? ''),
        ),
      ),
    );
  }
}

/// Hộp thoại kiểu modalShell() của web (thẻ rộng 620, tiêu đề 18px có biểu tượng, nút x).
Future<T?> showHrModal<T>(BuildContext context, {required String title, String? icon, required List<Widget> children}) =>
    showWebModal<T>(context, builder: (_) => ModalBody(title: title, icon: icon, children: children));

/// Một ô trong biểu mẫu. kind: text, money, num, select, date, time, color.
/// [row]: các ô cùng số (khác 0) nằm chung một hàng (.row của web), chia theo [flex]; [half]: hai ô một hàng.
class HrField {
  const HrField(this.key, this.label, {this.kind = 'text', this.value = '', this.options, this.optionsOf, this.hint, this.max, this.lines = 1, this.half = false, this.required = false, this.row = 0, this.flex = 1});
  final String key, label, kind, value;
  final Map<String, String>? options;
  final Map<String, String> Function(Map<String, String> v)? optionsOf; // lựa chọn đổi theo ô khác (chức vụ theo phòng ban)
  final String? hint;
  final int? max;
  final int lines;
  final bool half, required;
  final int row, flex;
}

/// Mở [HrFormDialog] kiểu modal của web; trả về true khi đã lưu.
Future<bool?> showHrForm(BuildContext context, HrFormDialog f) => showWebModal<bool>(context, builder: (_) => f);

/// Hộp thoại biểu mẫu (modalShell + form.vstack của web): lưu thì gọi [submit]; lỗi máy chủ hiện ngay trong hộp (như submitting() của web).
class HrFormDialog extends StatefulWidget {
  const HrFormDialog({super.key, required this.title, required this.fields, required this.submit, this.ok = 'Lưu', this.note, this.icon, this.okIcon});
  final String title, ok;
  final String? note, icon, okIcon;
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

  Widget _box(String text, String icon, {bool empty = false, VoidCallback? onTap, Widget? trail}) {
    final n = context.neo;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(color: n.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: n.line)),
          child: Row(
            children: [
              Expanded(
                child: Text(text, style: hrInputText.copyWith(color: empty ? n.faint : n.tx)),
              ),
              ?trail,
              NeoIcon(icon, size: 16, color: n.tx),
            ],
          ),
        ),
      ),
    );
  }

  Widget _input(HrField f) {
    final n = context.neo;
    switch (f.kind) {
      case 'select':
        final opts = f.optionsOf?.call(_v) ?? f.options!;
        if (!opts.containsKey(_v[f.key])) _v[f.key] = opts.keys.isEmpty ? '' : opts.keys.last; // như posOptions(): mặc định Nhân viên / Thành viên BLĐ
        return HrSelect(_v[f.key]!, opts, (x) => setState(() => _v[f.key] = x));
      case 'date' || 'time':
        final v = _v[f.key] ?? '';
        return _box(
          v.isEmpty ? (f.kind == 'date' ? 'dd/mm/yyyy' : '--:--') : (f.kind == 'date' ? dmy(v) : v),
          f.kind == 'date' ? 'calendar' : 'clock',
          empty: v.isEmpty,
          trail: v.isNotEmpty && f.kind == 'date' && !f.required
              ? Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Ib('x', iconSize: 14, size: 24, tip: 'Xoá ngày', onTap: () => setState(() => _v[f.key] = '')),
                )
              : null,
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
        );
      case 'color':
        const presets = ['#D0313A', '#E0884F', '#C9A227', '#11845A', '#14A38B', '#2F6BFF', '#8E44AD', '#D6409F', '#64748B'];
        final cur = (_v[f.key] ?? '').toUpperCase();
        // input type=color của web: ô cao 44 đệm 4, trong là thanh màu; bấm thì chọn trong bảng màu có sẵn
        return PopupMenuButton<String>(
          tooltip: 'Chọn màu',
          color: n.card,
          onSelected: (h) => setState(() => _v[f.key] = h),
          itemBuilder: (_) => [
            for (final h in presets)
              PopupMenuItem(
                value: h,
                child: Row(
                  children: [
                    Container(width: 22, height: 22, decoration: BoxDecoration(color: parseHex(h), borderRadius: BorderRadius.circular(6))),
                    const SizedBox(width: 10),
                    Text(h, style: TextStyle(color: n.tx, fontWeight: h == cur ? FontWeight.w700 : FontWeight.w400)),
                  ],
                ),
              ),
          ],
          child: Container(
            height: 44,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: n.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: n.line)),
            child: Container(decoration: BoxDecoration(color: parseHex(cur) ?? n.acc, borderRadius: BorderRadius.circular(4))),
          ),
        );
      default:
        final c = _c[f.key]!;
        return TextField(
          controller: c,
          maxLength: f.max,
          minLines: f.lines,
          maxLines: f.lines == 1 ? 1 : f.lines + 4,
          style: hrInputText.copyWith(color: n.tx),
          keyboardType: f.kind == 'text' ? (f.lines > 1 ? TextInputType.multiline : null) : const TextInputType.numberWithOptions(decimal: true),
          decoration: hrInput(context, hint: f.hint),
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
    // gom ô thành hàng: cùng [row] hoặc hai ô [half] liền nhau
    final rows = <List<HrField>>[];
    for (final f in widget.fields) {
      final last = rows.isEmpty ? null : rows.last;
      final join = last != null && ((f.row != 0 && last.first.row == f.row) || (f.row == 0 && f.half && last.length == 1 && last.first.half && last.first.row == 0));
      join ? last.add(f) : rows.add([f]);
    }
    Widget line(List<HrField> fs) => fs.length == 1
        ? hrField(context, fs.first.label, _input(fs.first))
        : LayoutBuilder(
            builder: (context, c) => c.maxWidth >= fs.length * 160 + (fs.length - 1) * 10
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final f in fs) ...[
                        if (f != fs.first) const SizedBox(width: 10),
                        Expanded(flex: f.flex, child: hrField(context, f.label, _input(f))),
                      ],
                    ],
                  )
                : Column(
                    children: [
                      for (final f in fs) ...[if (f != fs.first) const SizedBox(height: 26), hrField(context, f.label, _input(f))],
                    ],
                  ),
          );
    return ModalBody(
      title: widget.title,
      icon: widget.icon,
      children: [
        for (final r in rows) ...[const SizedBox(height: 14), line(r), const SizedBox(height: 12)],
        if (widget.note != null) ...[Text(widget.note!, style: TextStyle(color: n.mut, fontSize: 13)), const SizedBox(height: 12)],
        if (_err != null) ...[Text(_err!, style: TextStyle(color: n.bad, fontSize: 14, fontWeight: FontWeight.w600)), const SizedBox(height: 12)],
        Btn(widget.ok, kind: BtnKind.primary, icon: widget.okIcon, block: true, onTap: _busy ? null : _save),
      ],
    );
  }
}

/// Ảnh công ty (coFace của web): ảnh, không có thì chữ cái đầu, bo 14.
Widget coFace(Store s, Map c, double size) => Cav(s, c, size: size);

Widget _verified(BuildContext context, Map c, [double size = 14]) => c['badge'] == null ? const SizedBox.shrink() : VerifiedBadge(c, size: size);

// ---------------------------------------------------------------- Tìm việc / Tuyển NV, CTV (Beta)

const _ast = {'new': ('Đã gửi', ''), 'seen': ('Công ty đã xem', 'warn'), 'accepted': ('Được nhận', 'good'), 'rejected': ('Chưa phù hợp', 'bad')};

/// Mục Tìm việc: việc đang tuyển (tìm, lọc loại), đơn ứng tuyển của tôi, tin tuyển của công ty mình (Nhân sự / Ban lãnh đạo).
/// [inShell] false: trang của tài khoản cá nhân (không có header.top).
class JobsPage extends StatefulWidget {
  const JobsPage(this.store, {super.key, this.inShell = true});
  final Store store;
  final bool inShell;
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
        _load(); // câu báo do Store hiện chung toàn app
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
    final ok = await showWebModal<bool>(context, builder: (_) => _JobDetail(s, j));
    if (ok == true && mounted) {
      hrToast(context, 'Đã gửi hồ sơ ứng tuyển');
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final d = _d;
    final apps = d == null ? const <Map>[] : (d['myApps'] as List).cast<Map>();
    final tabs = [
      ('list', 'Việc đang tuyển', 'search'),
      ('apps', 'Đơn ứng tuyển của tôi${apps.isNotEmpty ? ' · ${apps.length}' : ''}', 'send'),
      if (d?['canPost'] == true) ('mine-co', 'Tin tuyển của ${d!['myCompany']}', 'briefcase'),
    ];
    final pad = attBodyPad(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.inShell) HrHeader('briefcase', 'Tìm việc · Tuyển NV, CTV', 'Việc làm và cộng tác viên từ các công ty trên NeoBusiness', beta: true, pad: 24, store: s),
        if (d != null || _err != null)
          HrTabs(tabs, _tab, (t) {
            setState(() => _tab = t);
            if (t != 'mine-co') _load();
          }, pad: 24),
        Expanded(
          child: _tab == 'mine-co'
              ? HrJobs(s, pad: pad.left)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: pad,
                    children: [
                      if (_err != null) Text(_err!, style: TextStyle(color: n.bad, fontSize: 14, fontWeight: FontWeight.w600)),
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
                                  leading: Container(
                                    width: 34,
                                    height: 34,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(10)),
                                    child: NeoIcon('briefcase', size: 18, color: n.acct),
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
  }

  List<Widget> _list(Map d) {
    final n = context.neo;
    final kinds = (d['kinds'] as Map).cast<String, String>();
    final jobs = (d['jobs'] as List).cast<Map>();
    final q = TextField(
      controller: _q,
      style: hrInputText.copyWith(color: n.tx),
      decoration: hrInput(context, hint: 'Tìm vị trí, công ty, nơi làm việc…'),
      onSubmitted: (_) => _load(),
    );
    final kind = HrSelect(_kind, {'': 'Mọi loại việc', ...kinds}, (v) => _kind = v);
    final go = Btn('Tìm', icon: 'search', onTap: _load);
    return [
      LayoutBuilder(
        builder: (context, c) => c.maxWidth >= 220 + 8 + 220 + 8 + 90
            ? Row(
                children: [
                  Expanded(child: q),
                  const SizedBox(width: 8),
                  SizedBox(width: 220, child: kind),
                  const SizedBox(width: 8),
                  go,
                ],
              )
            : Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  SizedBox(width: c.maxWidth, child: q),
                  SizedBox(width: c.maxWidth.clamp(0, 220).toDouble(), child: kind),
                  go,
                ],
              ),
      ),
      const SizedBox(height: 14),
      if (jobs.isEmpty) Text('Chưa có tin tuyển dụng phù hợp. Quay lại sau nhé, mục này đang được phát triển.', style: TextStyle(color: n.mut)),
      for (final j in jobs)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _JobCard(s, j, () => _open(j)),
        ),
    ];
  }
}

/// .jb-card: thẻ việc (viền đổi màu đỏ khi rê chuột).
class _JobCard extends StatefulWidget {
  const _JobCard(this.s, this.j, this.onTap);
  final Store s;
  final Map j;
  final VoidCallback onTap;
  @override
  State<_JobCard> createState() => _JobCardState();
}

class _JobCardState extends State<_JobCard> {
  bool _h = false;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final j = widget.j;
    final co = j['company'] as Map;
    Widget meta(String i, String t) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        NeoIcon(i, size: 13, color: n.mut),
        const SizedBox(width: 4),
        Text(t, style: TextStyle(color: n.mut, fontSize: 13)),
      ],
    );
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _h = true),
      onExit: (_) => setState(() => _h = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            color: n.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _h ? n.acc : n.line),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              coFace(widget.s, co, 44),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${j['title']}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: n.tx, height: 1.3)),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Flexible(
                          child: Text('${co['name']}', style: TextStyle(color: n.mut, fontSize: 13.5), overflow: TextOverflow.ellipsis),
                        ),
                        const SizedBox(width: 4),
                        _verified(context, co),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        HrChip('${j['kindName']}'),
                        if ('${j['location']}'.isNotEmpty) meta('pin', '${j['location']}'),
                        if ('${j['salary']}'.isNotEmpty) meta('coin', '${j['salary']}'),
                        Text(hrDate(j['updatedAt'] as int), style: TextStyle(color: n.faint, fontSize: 13)),
                      ],
                    ),
                  ],
                ),
              ),
              if (j['applied'] != null) ...[const SizedBox(width: 14), HrChip((_ast[j['applied']] ?? _ast['new']!).$1, tone: (_ast[j['applied']] ?? _ast['new']!).$2)],
            ],
          ),
        ),
      ),
    );
  }
}

/// Chi tiết tin + biểu mẫu ứng tuyển (jobDetail() của web). Trả về true khi đã gửi.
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
    return ModalBody(
      title: '${j['title']}',
      icon: 'briefcase',
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            coFace(widget.s, c, 56),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text('${c['name']}', style: TextStyle(fontWeight: FontWeight.w700, color: n.tx)),
                      ),
                      const SizedBox(width: 4),
                      _verified(context, c, 15),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text([j['kindName'], j['location'], j['salary']].where((x) => '${x ?? ''}'.isNotEmpty).join(' · '), style: TextStyle(color: n.mut)),
                ],
              ),
            ),
          ],
        ),
        if ('${j['description']}'.isNotEmpty) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(12)),
            child: SelectableText('${j['description']}', style: TextStyle(height: 1.55, fontSize: 14, color: n.tx)),
          ),
        ],
        const SizedBox(height: 14),
        if (applied)
          Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'Bạn đã ứng tuyển vị trí này. Theo dõi ở tab '),
                TextSpan(text: 'Đơn ứng tuyển của tôi', style: TextStyle(fontWeight: FontWeight.w700, color: n.mut)),
                const TextSpan(text: '.'),
              ],
            ),
            style: TextStyle(color: n.mut),
          )
        else ...[
          hrField(
            context,
            'Giới thiệu ngắn về bạn',
            TextField(
              controller: _note,
              minLines: 4,
              maxLines: 8,
              maxLength: 1500,
              style: hrInputText.copyWith(color: n.tx),
              decoration: hrInput(context, hint: 'Kinh nghiệm, thời gian có thể làm, link hồ sơ…'),
            ),
          ),
          const SizedBox(height: 26),
          hrField(
            context,
            'Số điện thoại (không bắt buộc)',
            TextField(
              controller: _phone,
              maxLength: 30,
              keyboardType: TextInputType.phone,
              style: hrInputText.copyWith(color: n.tx),
              decoration: hrInput(context),
            ),
          ),
          const SizedBox(height: 12),
          Text('Công ty thấy tên, email, ảnh và giới thiệu trong hồ sơ của bạn cùng lời nhắn này.', style: TextStyle(color: n.mut, fontSize: 13)),
          if (_err != null) ...[const SizedBox(height: 12), Text(_err!, style: TextStyle(color: n.bad, fontSize: 14, fontWeight: FontWeight.w600))],
          const SizedBox(height: 12),
          Btn('Ứng tuyển', kind: BtnKind.primary, icon: 'send', block: true, onTap: _busy ? null : _apply),
        ],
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
        _load(); // câu báo do Store hiện chung toàn app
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
    final ok = await showHrForm(
      context,
      HrFormDialog(
        title: j == null ? 'Đăng tin tuyển dụng' : 'Sửa tin tuyển dụng',
        icon: 'briefcase',
        ok: j == null ? 'Đăng tin' : 'Lưu',
        fields: [
          HrField('title', 'Vị trí cần tuyển', value: '${j?['title'] ?? ''}', max: 120, required: true, hint: 'Ví dụ: Nhân viên kinh doanh, CTV viết bài'),
          HrField('kind', 'Loại việc', kind: 'select', value: '${j?['kind'] ?? kinds.keys.first}', options: kinds, row: 1),
          HrField('location', 'Nơi làm việc', value: '${j?['location'] ?? ''}', max: 120, row: 1, hint: 'Hà Nội / Từ xa'),
          HrField('salary', 'Mức lương / thù lao', value: '${j?['salary'] ?? ''}', max: 80, row: 1, hint: '10–15 triệu, thoả thuận…'),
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
        padding: attBodyPad(context),
        children: [
          if (_err != null) Text(_err!, style: TextStyle(color: n.bad, fontSize: 14, fontWeight: FontWeight.w600)),
          if (_d == null && _err == null) Text('Đang tải…', style: TextStyle(color: n.mut)),
          if (_d != null) ...[
            hrPanel(
              context,
              gap: 0,
              title: 'Tin tuyển dụng của công ty',
              trailing: Btn('Đăng tin', kind: BtnKind.primary, icon: 'plus', onTap: () => _edit(null)),
              children: [
                const SizedBox(height: 8),
                Text.rich(
                  TextSpan(
                    children: [
                      const TextSpan(text: 'Tin hiện công khai ở mục '),
                      TextSpan(text: 'Tìm việc', style: TextStyle(fontWeight: FontWeight.w700, color: n.mut)),
                      const TextSpan(text: ' cho mọi người dùng NeoBusiness. Ứng viên được nhận sẽ chuyển sang tab '),
                      TextSpan(text: 'Chờ duyệt', style: TextStyle(fontWeight: FontWeight.w700, color: n.mut)),
                      const TextSpan(text: ' của Nhân sự để xếp phòng ban.'),
                    ],
                  ),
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
        gap: 0,
        children: [
          LayoutBuilder(
            builder: (context, c) {
              final head = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('${j['title']}', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: n.tx)),
                      open ? const HrChip('Đang tuyển', tone: 'good') : const HrChip('Đã đóng'),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text([j['kindName'], j['location'], j['salary']].where((x) => '${x ?? ''}'.isNotEmpty).join(' · '), style: TextStyle(color: n.mut)),
                ],
              );
              final btns = [
                Btn('Sửa', icon: 'edit', iconSize: 14, small: true, onTap: () => _edit(j)),
                Btn(open ? 'Đóng tin' : 'Mở lại', small: true, onTap: () => _call('/api/hr/jobs/${j['id']}', {'status': open ? 'closed' : 'open'})),
              ];
              if (c.maxWidth < 420) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [head, const SizedBox(height: 10), Wrap(spacing: 10, children: btns)],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: head),
                  for (final b in btns) ...[const SizedBox(width: 10), b],
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Text('ỨNG VIÊN · ${apps.length}', style: TextStyle(fontWeight: FontWeight.w800, color: n.faint, fontSize: 11, letterSpacing: .66)),
          const SizedBox(height: 6),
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
                      Btn('Nhận', kind: BtnKind.good, small: true, onTap: () => _call('/api/hr/applications/${a['id']}', {'status': 'accepted'}, 'Đã nhận ứng viên. Xếp phòng ban ở tab Chờ duyệt.', 5000)),
                      Btn('Từ chối', small: true, onTap: () => _call('/api/hr/applications/${a['id']}', {'status': 'rejected'}, 'Đã từ chối')),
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

/// Bảng table.rtable của web: rộng ≥ 1100 là bảng (th 12/600 --faint, td đệm 10, kẻ dưới);
/// hẹp hơn thì mỗi dòng thành thẻ lưới (ô ≥ 150px, nhãn chữ hoa 11px), ô đầu và ô nút cuối chiếm cả hàng.
class HrTable extends StatelessWidget {
  const HrTable(this.cols, this.rows, {super.key});
  final List<String> cols; // nhãn cột ('' = cột nút, không nhãn)
  final List<List<Widget>> rows;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth > 1100) {
          final line = BoxDecoration(border: Border(bottom: BorderSide(color: n.line)));
          return Table(
            defaultColumnWidth: const IntrinsicColumnWidth(flex: 1),
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: [
              TableRow(
                decoration: line,
                children: [
                  for (final h in cols)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      child: Text(h, style: TextStyle(fontSize: 12, color: n.faint, fontWeight: FontWeight.w600)),
                    ),
                ],
              ),
              for (final r in rows)
                TableRow(
                  decoration: line,
                  children: [for (final x in r) Padding(padding: const EdgeInsets.all(10), child: x)],
                ),
            ],
          );
        }
        final w = c.maxWidth - 4;
        final k = ((w + 16) / (150 + 16)).floor().clamp(1, 20);
        final cw = (w - 16 * (k - 1)) / k;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final r in rows)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 14),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: n.line))),
                child: Wrap(
                  spacing: 16,
                  runSpacing: 10,
                  children: [
                    for (var i = 0; i < r.length; i++)
                      SizedBox(
                        width: i == 0 || cols[i].isEmpty ? w : cw,
                        child: i == 0 || cols[i].isEmpty
                            ? Align(alignment: Alignment.centerLeft, child: r[i])
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(cols[i].toUpperCase(), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: .44, color: n.faint)),
                                  const SizedBox(height: 4),
                                  r[i],
                                ],
                              ),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// input[type=checkbox] 18px tô màu --acc (accent-color của web).
Widget hrCheck(BuildContext context, bool v, ValueChanged<bool> on, {String? label}) {
  final n = context.neo;
  return Semantics(
    label: label,
    child: SizedBox(
      width: 18,
      height: 18,
      child: Checkbox(
        value: v,
        onChanged: (x) => on(x ?? false),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        activeColor: n.acc,
        side: BorderSide(color: n.mut, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
      ),
    ),
  );
}

/// .seg của web: nền --card2 đệm 3 bo 10; nút cao 32 chữ 13/600, nút chọn nền --card có bóng.
/// [expand]: các nút chia đều cả hàng (.cashbook .seg); không thì xuống dòng khi hẹp.
Widget hrSeg(BuildContext context, List<(String, String)> items, String value, ValueChanged<String> onChanged, {bool expand = false}) {
  final n = context.neo;
  Widget b((String, String) it) {
    final label = Text(it.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: it.$1 == value ? n.tx : n.mut));
    final on = it.$1 == value;
    return Semantics(
      button: true,
      selected: on,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => onChanged(it.$1),
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: on ? n.card : null,
              borderRadius: BorderRadius.circular(8),
              boxShadow: on ? [BoxShadow(color: Colors.black.withValues(alpha: .15), blurRadius: 3, offset: const Offset(0, 1))] : null,
            ),
            // có alignment thì Container giãn hết chiều ngang: chỉ căn giữa khi các nút chia đều hàng
            child: expand ? Center(child: label) : Row(mainAxisSize: MainAxisSize.min, children: [Flexible(child: label)]),
          ),
        ),
      ),
    );
  }

  return Container(
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(10)),
    child: expand
        ? Row(
            children: [
              for (final (i, it) in items.indexed) ...[if (i > 0) const SizedBox(width: 2), Expanded(child: b(it))],
            ],
          )
        : Wrap(spacing: 2, runSpacing: 2, children: [for (final it in items) b(it)]),
  );
}
