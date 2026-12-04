import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'requests.dart' show fmtDay, fnum, monthName, shiftMonth, thousands, vnDay, vnd;

// ---------------------------------------------------------------- phần dùng chung cho Thu chi, Hợp đồng, Dashboard (giống web)

/// Số tiền gọn: 1,25 tỷ · 250 tr · 30k (giống vndShort của web).
String vndShort(num? v) {
  final n = v ?? 0;
  final a = n.abs();
  final s = n < 0 ? '−' : '';
  String f(num x, int d) => fnum(double.parse(x.toStringAsFixed(d)));
  if (a >= 1e9) return '$s${f(a / 1e9, a >= 1e10 ? 1 : 2)} tỷ';
  if (a >= 1e6) return '$s${f(a / 1e6, a >= 1e8 ? 0 : 1)} tr';
  if (a >= 1e3) return '$s${(a / 1e3).round()}k';
  return '$s${fnum(a)}';
}

/// Ô nhập tiền: chỉ nhận số, tự chấm hàng nghìn khi gõ (250.000.000).
final moneyFormatter = TextInputFormatter.withFunction((_, v) {
  final d = v.text.replaceAll(RegExp(r'\D'), '');
  final t = d.isEmpty ? '' : thousands(int.parse(d.length > 15 ? d.substring(0, 15) : d));
  return TextEditingValue(
    text: t,
    selection: TextSelection.collapsed(offset: t.length),
  );
});

const warnColor = Color(0xFFF5B84A);

/// Màu hai dãy số của biểu đồ (--s1 thu / --s2 chi), theo sáng / tối.
Color seriesColor(BuildContext context, int i) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return i == 0 ? (dark ? const Color(0xFF3987E5) : const Color(0xFF2A78D6)) : (dark ? const Color(0xFFD95926) : const Color(0xFFEB6834));
}

void bizToast(BuildContext context, String m) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(m)));

/// Lưu CSV (UTF-8 có BOM để Excel đọc đúng dấu), giống nút tải của web.
Future<void> saveCsv(BuildContext context, String name, List<List<Object?>> rows) async {
  String cell(Object? v) => '"${'${v ?? ''}'.replaceAll('"', '""')}"';
  final text = '﻿${rows.map((r) => r.map(cell).join(',')).join('\r\n')}';
  try {
    final saved = await FilePicker.saveFile(fileName: name, bytes: Uint8List.fromList(utf8.encode(text)), mimeType: 'text/csv');
    if (saved != null && context.mounted) bizToast(context, 'Đã lưu $name');
  } catch (_) {
    if (context.mounted) bizToast(context, 'Không lưu được tệp');
  }
}

/// Đầu trang: biểu tượng, tiêu đề, dòng mô tả, nút bên phải.
class BizHeader extends StatelessWidget {
  const BizHeader(this.icon, this.title, this.sub, {super.key, this.action});
  final IconData icon;
  final String title, sub;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: n.acc.withValues(alpha: .14), borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, size: 20, color: n.acct),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                ),
                Text(
                  sub,
                  style: TextStyle(color: n.mut, fontSize: 13),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (action != null) ...[const SizedBox(width: 8), action!],
        ],
      ),
    );
  }
}

/// Khung trắng bo góc như .panel của web.
class BizPanel extends StatelessWidget {
  const BizPanel({super.key, this.title, this.icon, this.extra, required this.child});
  final String? title;
  final IconData? icon;
  final String? extra; // chữ nhỏ mờ sau tiêu đề
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: n.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: n.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Semantics(
                header: true,
                child: Text.rich(
                  TextSpan(
                    children: [
                      if (icon != null)
                        WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: Padding(padding: const EdgeInsets.only(right: 6), child: Icon(icon, size: 18)),
                        ),
                      TextSpan(text: title),
                      if (extra != null)
                        TextSpan(
                          text: ' · $extra',
                          style: TextStyle(color: n.faint, fontSize: 13, fontWeight: FontWeight.w500),
                        ),
                    ],
                  ),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          child,
        ],
      ),
    );
  }
}

/// Ô số liệu (.kpi).
class KpiTile extends StatelessWidget {
  const KpiTile(this.label, this.value, {super.key, this.sub, this.color, this.subWidget});
  final String label, value;
  final String? sub;
  final Color? color;
  final Widget? subWidget;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: n.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: n.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: n.mut, fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: color, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 20,
            child: Align(
              alignment: Alignment.centerLeft,
              child:
                  subWidget ??
                  Text(
                    sub ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: n.faint),
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Lưới đều cột (hàng nào thiếu thì để trống), mỗi hàng cao bằng ô cao nhất.
Widget bizGrid(List<Widget> items, int cols, {double gap = 12}) => Column(
  children: [
    for (var i = 0; i < items.length; i += cols) ...[
      if (i > 0) SizedBox(height: gap),
      IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var k = 0; k < cols; k++) ...[if (k > 0) SizedBox(width: gap), Expanded(child: i + k < items.length ? items[i + k] : const SizedBox())],
          ],
        ),
      ),
    ],
  ],
);

/// Nhãn nhỏ có màu (.st / .chip).
class StChip extends StatelessWidget {
  const StChip(this.text, this.color, {super.key, this.icon});
  final String text;
  final Color color;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: color.withValues(alpha: .15), borderRadius: BorderRadius.circular(8)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Icon(icon, size: 12, color: color), const SizedBox(width: 4)],
        Text(
          text,
          style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );
}

/// Nút xoá kiểu web: bấm lần đầu chỉ hỏi lại (đỏ lên), bấm lần nữa mới làm.
class SureTap extends StatefulWidget {
  const SureTap({super.key, required this.hint, required this.onConfirm, required this.builder});
  final String hint;
  final Future<void> Function() onConfirm;
  final Widget Function(bool sure, VoidCallback? onTap) builder;
  @override
  State<SureTap> createState() => _SureTapState();
}

class _SureTapState extends State<SureTap> {
  bool _sure = false, _busy = false;
  Future<void> _tap() async {
    if (!_sure) {
      setState(() => _sure = true);
      return bizToast(context, widget.hint);
    }
    setState(() => _busy = true);
    try {
      await widget.onConfirm();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(_sure, _busy ? null : _tap);
}

Widget trashButton(BuildContext context, {required String hint, required String label, required Future<void> Function() onConfirm, double size = 16}) => SureTap(
  hint: hint,
  onConfirm: onConfirm,
  builder: (sure, tap) => IconButton(
    tooltip: label,
    visualDensity: VisualDensity.compact,
    onPressed: tap,
    icon: Icon(Icons.delete_outline, size: size, color: sure ? context.neo.bad : context.neo.faint),
  ),
);

/// Ô chọn ngày yyyy-mm-dd (có thể bỏ trống nếu [clearable]).
class DayField extends StatelessWidget {
  const DayField(this.label, this.value, this.onChanged, {super.key, this.clearable = false});
  final String label;
  final String? value;
  final ValueChanged<String?> onChanged;
  final bool clearable;
  @override
  Widget build(BuildContext context) {
    final v = value;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () async {
        final now = DateTime.now();
        final init = v != null ? DateTime.parse(v) : now;
        final d = await showDatePicker(context: context, initialDate: init, firstDate: DateTime(2000), lastDate: DateTime(now.year + 20));
        if (d != null) onChanged('${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}');
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: clearable && v != null
              ? IconButton(tooltip: 'Bỏ ngày', icon: const Icon(Icons.close, size: 18), onPressed: () => onChanged(null))
              : const Icon(Icons.calendar_today_outlined, size: 18),
        ),
        child: Text(v == null ? '—' : '${v.substring(8, 10)}/${v.substring(5, 7)}/${v.substring(0, 4)}'),
      ),
    );
  }
}

/// Một dòng sổ thu chi (.cashr): [ngày] · Thu/Chi · hạng mục + lý do · số tiền · nút xoá.
class CashRowTile extends StatelessWidget {
  const CashRowTile(this.r, {super.key, this.showDay = false, this.onDelete, this.signed = true, this.sourceExcel = 'Excel'});
  final Map r;
  final bool showDay, signed;
  final String sourceExcel;
  final Future<void> Function()? onDelete;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final inn = r['kind'] == 'in';
    final src = r['source'] == 'contract'
        ? ' · từ hợp đồng'
        : r['source'] == 'excel'
        ? ' · $sourceExcel'
        : '';
    final reason = '${r['reason'] ?? ''}';
    final project = '${r['project'] ?? ''}';
    return LayoutBuilder(
      builder: (context, box) {
        final dayCol = showDay && box.maxWidth >= 440; // màn hẹp: ngày lên dòng phụ thay vì một cột riêng
        final dayPre = showDay && !dayCol ? '${fmtDay(r['day'] as String)} · ' : '';
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: n.line.withValues(alpha: .5))),
          ),
          child: Row(
            children: [
              if (dayCol)
                SizedBox(
                  width: 72,
                  child: Text(fmtDay(r['day'] as String), style: TextStyle(color: n.mut, fontSize: 13)),
                ),
              StChip(inn ? 'Thu' : 'Chi', inn ? n.good : n.bad),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${r['category']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                    ),
                    Text(
                      '$dayPre${reason.isEmpty ? '—' : reason}${project.isNotEmpty ? ' · $project' : ''}$src',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: n.mut, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${signed ? (inn ? '+' : '−') : ''}${vnd(r['amount'] as num)}',
                style: TextStyle(fontWeight: FontWeight.w700, color: signed ? (inn ? n.good : n.bad) : null, fontFeatures: const [FontFeature.tabularFigures()]),
              ),
              if (onDelete != null) trashButton(context, hint: 'Bấm lần nữa để xoá khoản này', label: 'Xoá khoản này', onConfirm: onDelete!) else if (showDay || signed) const SizedBox(width: 40),
            ],
          ),
        );
      },
    );
  }
}

/// Hạng mục gợi ý sẵn (giống web).
const cashCats = {
  'in': ['Doanh thu bán hàng', 'Doanh thu dịch vụ', 'Vốn góp, vay', 'Thu khác'],
  'out': ['Lương, thưởng', 'Thuê văn phòng', 'Điện, nước, internet', 'Marketing, quảng cáo', 'Thiết bị, phần mềm', 'Đi lại, tiếp khách', 'Văn phòng phẩm', 'Thuế, phí', 'Chi khác'],
};

String monthEnd(String m) {
  final d = DateTime.utc(int.parse(m.substring(0, 4)), int.parse(m.substring(5, 7)) + 1, 0);
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

num sumKind(List<Map> rows, String k) => rows.where((r) => r['kind'] == k).fold<num>(0, (a, r) => a + (r['amount'] as num));

/// Ô gõ có gợi ý (thay cho <datalist> của web).
class SuggestField extends StatefulWidget {
  const SuggestField(this.controller, this.label, this.options, {super.key, this.maxLength = 120});
  final TextEditingController controller;
  final String label;
  final List<String> options;
  final int maxLength;
  @override
  State<SuggestField> createState() => _SuggestFieldState();
}

class _SuggestFieldState extends State<SuggestField> {
  final _focus = FocusNode();
  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RawAutocomplete<String>(
    textEditingController: widget.controller,
    focusNode: _focus,
    optionsBuilder: (v) => widget.options.where((o) => o.toLowerCase().contains(v.text.toLowerCase()) && o != v.text),
    fieldViewBuilder: (context, c, f, _) => TextField(
      controller: c,
      focusNode: f,
      inputFormatters: [LengthLimitingTextInputFormatter(widget.maxLength)],
      decoration: InputDecoration(labelText: widget.label),
    ),
    optionsViewBuilder: (context, onSelected, opts) => Align(
      alignment: Alignment.topLeft,
      child: Material(
        elevation: 4,
        borderRadius: BorderRadius.circular(10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 220, maxWidth: 360),
          child: ListView(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            children: [for (final o in opts) ListTile(dense: true, title: Text(o), onTap: () => onSelected(o))],
          ),
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------- mục Thu chi (sổ thu chi theo tháng)

/// Mục "Thu chi": Ban lãnh đạo / quản trị viên, khi nền tảng bật phần tiền (`features.money`).
class CashPage extends StatefulWidget {
  const CashPage(this.store, {super.key});
  final Store store;
  @override
  State<CashPage> createState() => _CashPageState();
}

class _CashPageState extends State<CashPage> {
  Store get s => widget.store;
  late String _month = vnDay().substring(0, 7);
  String _kind = 'out';
  List<Map>? _rows, _all;
  String? _err;
  bool _busy = false;
  final _amount = TextEditingController(), _reason = TextEditingController(), _project = TextEditingController();
  String? _cat;
  late String _day = vnDay();

  bool get _moneyOn => s.features['money'] != false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    _project.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!_moneyOn) return;
    final to = monthEnd(_month);
    try {
      final r = await Future.wait([s.api.get('/api/cash?from=$_month-01&to=$to'), s.api.get('/api/cash?from=2000-01-01&to=$to')]);
      _rows = ((r[0] as Map)['rows'] as List).cast<Map>();
      _all = ((r[1] as Map)['rows'] as List).cast<Map>();
      _err = null;
    } on ApiError catch (e) {
      _err = e.message;
    }
    _day = _month == vnDay().substring(0, 7) ? vnDay() : '$_month-01';
    if (mounted) setState(() {});
  }

  void _shift(int k) {
    setState(() {
      _month = shiftMonth(_month, k);
      _rows = null;
    });
    _load();
  }

  List<String> _cats(String k) => {...cashCats[k]!, ...?_all?.where((r) => r['kind'] == k).map((r) => '${r['category']}')}.toList();

  Future<void> _save() async {
    if (_amount.text.isEmpty) return bizToast(context, 'Nhập số tiền');
    setState(() => _busy = true);
    try {
      await s.api.post('/api/cash', {'amount': _amount.text, 'day': _day, 'category': _cat ?? _cats(_kind).first, 'reason': _reason.text, 'project': _project.text, 'kind': _kind});
      if (!mounted) return;
      bizToast(context, 'Đã ghi vào sổ');
      _amount.clear();
      _reason.clear();
      _project.clear();
      _month = _day.substring(0, 7);
      await _load();
    } on ApiError catch (e) {
      if (mounted) bizToast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _del(Map r) async {
    try {
      await s.api.post('/api/cash/${r['id']}/delete');
      if (mounted) bizToast(context, 'Đã xoá');
      await _load();
    } on ApiError catch (e) {
      if (mounted) bizToast(context, e.message);
    }
  }

  void _csv() => saveCsv(context, 'thu-chi-$_month.csv', [
    ['Ngày', 'Thu/Chi', 'Hạng mục', 'Số tiền', 'Ghi chú', 'Dự án'],
    for (final r in _rows!.reversed) [r['day'], r['kind'] == 'in' ? 'Thu' : 'Chi', r['category'], r['amount'], r['reason'], r['project']],
  ]);

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final head = BizHeader(Icons.paid_outlined, 'Thu chi', 'Sổ thu chi của ${s.company['name'] ?? ''} · ghi lại mỗi khi có tiền vào hoặc tiền ra');
    if (!_moneyOn) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          head,
          BizPanel(
            title: 'Đang tạm ẩn',
            icon: Icons.lock_outline,
            child: Text('Phần thu chi đang tạm ẩn trong đợt chạy thử.', style: TextStyle(color: n.mut)),
          ),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 900;
        final rows = _rows, all = _all;
        final body = <Widget>[
          head,
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(tooltip: 'Tháng trước', onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left)),
                  Text(monthName(_month), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  IconButton(tooltip: 'Tháng sau', onPressed: () => _shift(1), icon: const Icon(Icons.chevron_right)),
                ],
              ),
              OutlinedButton.icon(onPressed: rows == null || rows.isEmpty ? null : _csv, icon: const Icon(Icons.download, size: 16), label: const Text('Tải Excel (CSV)')),
            ],
          ),
          const SizedBox(height: 12),
        ];
        if (_err != null) {
          body.add(Text(_err!, style: TextStyle(color: n.bad)));
        } else if (rows == null || all == null) {
          body.add(
            const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator()),
            ),
          );
        } else {
          final tin = sumKind(rows, 'in'), tout = sumKind(rows, 'out'), net = tin - tout, bal = sumKind(all, 'in') - sumKind(all, 'out');
          body.add(
            bizGrid([
              KpiTile('Thu trong tháng', vnd(tin), color: n.good),
              KpiTile('Chi trong tháng', vnd(tout), color: n.bad),
              KpiTile('Còn lại tháng này', vnd(net), color: net >= 0 ? n.good : n.bad),
              KpiTile('Số dư đến cuối tháng', vnd(bal), color: bal >= 0 ? null : n.bad),
            ], c.maxWidth >= 1000 ? 4 : 2),
          );
          body.add(const SizedBox(height: 16));
          final form = _form(n, all);
          final list = _list(n, rows);
          body.add(
            wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 380, child: form),
                      const SizedBox(width: 16),
                      Expanded(child: list),
                    ],
                  )
                : Column(children: [form, const SizedBox(height: 16), list]),
          );
        }
        return RefreshIndicator(
          onRefresh: _load,
          child: ListView(padding: const EdgeInsets.all(20), children: body),
        );
      },
    );
  }

  Widget _form(Neo n, List<Map> all) {
    final cats = _cats(_kind);
    if (_cat == null || !cats.contains(_cat)) _cat = cats.first;
    return BizPanel(
      title: 'Ghi một khoản',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'in', label: Text('Tiền vào (thu)')),
              ButtonSegment(value: 'out', label: Text('Tiền ra (chi)')),
            ],
            selected: {_kind},
            onSelectionChanged: (v) => setState(() {
              _kind = v.first;
              _cat = null;
            }),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _amount,
                  keyboardType: TextInputType.number,
                  inputFormatters: [moneyFormatter],
                  decoration: const InputDecoration(labelText: 'Số tiền (₫)'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: DayField('Ngày', _day, (v) => setState(() => _day = v ?? _day))),
            ],
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: ValueKey(_kind),
            initialValue: _cat,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Hạng mục'),
            items: [
              for (final c in cats)
                DropdownMenuItem(
                  value: c,
                  child: Text(c, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setState(() => _cat = v),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reason,
            inputFormatters: [LengthLimitingTextInputFormatter(300)],
            decoration: const InputDecoration(labelText: 'Ghi chú (trả cho ai, mua gì)'),
          ),
          const SizedBox(height: 12),
          SuggestField(_project, 'Dự án (không bắt buộc)', {...all.map((r) => '${r['project'] ?? ''}').where((p) => p.isNotEmpty)}.toList()),
          const SizedBox(height: 12),
          FilledButton(onPressed: _busy ? null : _save, child: const Text('Ghi vào sổ')),
          const SizedBox(height: 12),
          Text(
            'Mẹo: ghi ngay khi phát sinh, chụp hoá đơn / chứng từ cất vào Kho file. Cuối tháng so số dư với tài khoản ngân hàng và tiền mặt; lệch thì tìm khoản quên ghi.',
            style: TextStyle(color: n.mut, fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _list(Neo n, List<Map> rows) {
    final days = {for (final r in rows) r['day'] as String}.toList();
    return BizPanel(
      title: 'Các khoản trong tháng · ${rows.length}',
      child: rows.isEmpty
          ? Text('Tháng này chưa ghi khoản nào.', style: TextStyle(color: n.mut))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final d in days) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
                    child: Text(
                      fmtDay(d),
                      style: TextStyle(fontWeight: FontWeight.w800, color: n.mut, fontSize: 13),
                    ),
                  ),
                  for (final r in rows.where((r) => r['day'] == d)) CashRowTile(r, key: ValueKey(r['id']), sourceExcel: 'nhập Excel', onDelete: r['source'] == 'contract' ? null : () => _del(r)),
                ],
              ],
            ),
    );
  }
}
