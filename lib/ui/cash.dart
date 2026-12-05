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
import 'jobs.dart' show HrHeader, hrIcon, hrSeg, hrToast;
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


/// Màu hai dãy số của biểu đồ (--s1 thu / --s2 chi), theo sáng / tối.
Color seriesColor(BuildContext context, int i) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return i == 0 ? (dark ? const Color(0xFF3987E5) : const Color(0xFF2A78D6)) : (dark ? const Color(0xFFD95926) : const Color(0xFFEB6834));
}

void bizToast(BuildContext context, String m) => hrToast(context, m);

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

/// Đầu trang header.top (xem HrHeader): biểu tượng, tiêu đề, dòng mô tả, nút bên phải, nút sáng/tối.
class BizHeader extends StatelessWidget {
  const BizHeader(this.icon, this.title, this.sub, {super.key, this.action, this.store});
  final Object icon; // tên biểu tượng web hoặc IconData
  final String title, sub;
  final Widget? action;
  final Store? store;
  @override
  Widget build(BuildContext context) => HrHeader(icon, title, sub, pad: 24, store: store, actions: [?action]);
}

/// Khung .panel của web (đệm 20, bo 14; h2 [titleSize] cách nội dung [titleGap]).
class BizPanel extends StatelessWidget {
  const BizPanel({super.key, this.title, this.icon, this.extra, required this.child, this.titleSize = 17, this.titleGap = 4, this.trailing});
  final String? title;
  final Object? icon;
  final String? extra; // chữ nhỏ mờ sau tiêu đề
  final Widget child;
  final double titleSize, titleGap;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Container(
      padding: const EdgeInsets.all(20),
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
              padding: EdgeInsets.only(bottom: titleGap),
              child: Row(
                children: [
                  if (icon != null) ...[hrIcon(icon, 18, n.tx), const SizedBox(width: 6)],
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: title),
                            if (extra != null)
                              TextSpan(
                                text: ' · $extra',
                                style: TextStyle(color: n.faint, fontSize: 13, fontWeight: FontWeight.w500),
                              ),
                          ],
                        ),
                        style: TextStyle(fontSize: titleSize, fontWeight: FontWeight.w700, color: n.tx, height: 1.3),
                      ),
                    ),
                  ),
                  ?trailing,
                ],
              ),
            ),
          child,
        ],
      ),
    );
  }
}

/// Ô số liệu .kpi: nhãn 13/600, số 26/800 (sổ thu chi nhỏ hơn: [valueSize]), dòng phụ 12 --faint.
class KpiTile extends StatelessWidget {
  const KpiTile(this.label, this.value, {super.key, this.sub, this.color, this.subWidget, this.valueSize = 26});
  final String label, value;
  final String? sub;
  final Color? color;
  final Widget? subWidget;
  final double valueSize;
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
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: valueSize, fontWeight: FontWeight.w800, color: color ?? n.tx, height: 1.25, fontFeatures: const [FontFeature.tabularFigures()]),
          ),
          if (sub != null || subWidget != null) ...[
            const SizedBox(height: 4),
            SizedBox(
              height: 16,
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

/// Số cột .kpis: 4 cột, cửa sổ ≤ 1200px còn 2 (theo @media của web).
int kpiCols(BuildContext c) => MediaQuery.sizeOf(c).width > 1200 ? 4 : 2;

/// Nhãn nhỏ có màu .st (Thu / Chi): đệm 2 7, bo 6, chữ 11/700.
class StChip extends StatelessWidget {
  const StChip(this.text, this.color, {super.key, this.icon});
  final String text;
  final Color color;
  final Object? icon;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(color: color.withValues(alpha: .14), borderRadius: BorderRadius.circular(6)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[hrIcon(icon, 12, color), const SizedBox(width: 3)],
        Text(
          text,
          style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700, height: 1.35),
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

/// .ib thùng rác (bấm lần đầu thành .sure đỏ). [box]: cỡ nút (32, .ib.xs 24).
Widget trashButton(BuildContext context, {required String hint, required String label, required Future<void> Function() onConfirm, double size = 16, double box = 32}) => SureTap(
  hint: hint,
  onConfirm: onConfirm,
  builder: (sure, tap) => Ib('trash', tip: label, onTap: tap, size: box, iconSize: size, bg: sure ? context.neo.bad : null, color: sure ? Colors.white : null, hoverColor: sure ? Colors.white : null),
);

/// Ô chọn ngày kiểu label.fl > input[type=date] (cao 42, chữ 15); [clearable]: có nút bỏ ngày.
class DayField extends StatelessWidget {
  const DayField(this.label, this.value, this.onChanged, {super.key, this.clearable = false});
  final String label;
  final String? value;
  final ValueChanged<String?> onChanged;
  final bool clearable;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final v = value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: n.mut)),
        const SizedBox(height: 7),
        MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () async {
              final now = DateTime.now();
              final init = v != null ? DateTime.parse(v) : now;
              final d = await showDatePicker(context: context, initialDate: init, firstDate: DateTime(2000), lastDate: DateTime(now.year + 20));
              if (d != null) onChanged('${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}');
            },
            child: Container(
              height: 42,
              padding: const EdgeInsets.only(left: 12, right: 10),
              decoration: BoxDecoration(color: n.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: n.line)),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      v == null ? 'dd/mm/yyyy' : '${v.substring(8, 10)}/${v.substring(5, 7)}/${v.substring(0, 4)}',
                      style: TextStyle(fontSize: 15, color: v == null ? n.faint : n.tx),
                    ),
                  ),
                  if (clearable && v != null) Ib('x', tip: 'Bỏ ngày', size: 24, iconSize: 14, onTap: () => onChanged(null)),
                  NeoIcon('calendar', size: 16, color: n.tx),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Ô gõ kiểu label.fl > input (cao 42, chữ 15).
Widget flField(BuildContext context, String label, TextEditingController c, {String? hint, List<TextInputFormatter>? fmt, TextInputType? kb, int lines = 1, int? max}) {
  final n = context.neo;
  return Fl(
    label,
    TextField(
      controller: c,
      keyboardType: kb,
      minLines: lines,
      maxLines: lines == 1 ? 1 : lines + 3,
      inputFormatters: [...?fmt, if (max != null) LengthLimitingTextInputFormatter(max)],
      style: TextStyle(fontSize: 15, color: n.tx),
      decoration: flInput(context, hint: hint),
    ),
  );
}

/// Một dòng sổ thu chi .cashr: [ngày 76] · Thu/Chi · hạng mục + lý do · số tiền · nút xoá.
/// [book]: kiểu trong sổ Thu chi (chữ 14, cột nhãn 44, nút 32).
class CashRowTile extends StatelessWidget {
  const CashRowTile(this.r, {super.key, this.showDay = false, this.onDelete, this.signed = true, this.sourceExcel = 'Excel', this.book = false});
  final Map r;
  final bool showDay, signed, book;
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
    final fs = book ? 14.0 : 13.0;
    return LayoutBuilder(
      builder: (context, box) {
        final dayCol = showDay && box.maxWidth >= 440; // màn hẹp: ngày lên dòng phụ thay vì một cột riêng
        final dayPre = showDay && !dayCol ? '${fmtDay(r['day'] as String)} · ' : '';
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: n.line.withValues(alpha: .5))),
          ),
          child: Row(
            children: [
              if (dayCol) ...[
                SizedBox(
                  width: 76,
                  child: Text(fmtDay(r['day'] as String), style: TextStyle(color: n.mut, fontSize: fs)),
                ),
                const SizedBox(width: 10),
              ],
              SizedBox(
                width: book ? 44 : 40,
                child: Align(alignment: Alignment.centerLeft, child: FittedBox(fit: BoxFit.scaleDown, child: StChip(inn ? 'Thu' : 'Chi', inn ? n.good : n.bad))),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${r['category']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: fs, color: n.tx, height: 1.25),
                    ),
                    Text(
                      '$dayPre${reason.isEmpty ? '—' : reason}${project.isNotEmpty ? ' · $project' : ''}$src',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: n.mut, fontSize: fs * .8333, height: 1.3),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${signed ? (inn ? '+' : '−') : ''}${vnd(r['amount'] as num)}',
                style: TextStyle(fontSize: fs, fontWeight: FontWeight.w700, color: signed ? (inn ? n.good : n.bad) : n.tx, fontFeatures: const [FontFeature.tabularFigures()]),
              ),
              const SizedBox(width: 10),
              if (onDelete != null)
                trashButton(context, hint: 'Bấm lần nữa để xoá khoản này', label: 'Xoá khoản này', onConfirm: onDelete!, box: book ? 32 : 24, size: book ? 16 : 13)
              else
                SizedBox(width: book ? 32 : 24),
            ],
          ),
        );
      },
    );
  }
}

/// .cash-list: cao tối đa 70% cửa sổ, cuộn bên trong.
Widget cashList(BuildContext context, List<Widget> rows) => ConstrainedBox(
  constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .7),
  child: SingleChildScrollView(
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
  ),
);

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
    fieldViewBuilder: (context, c, f, _) => Fl(
      widget.label,
      TextField(
        controller: c,
        focusNode: f,
        style: TextStyle(fontSize: 15, color: context.neo.tx),
        inputFormatters: [LengthLimitingTextInputFormatter(widget.maxLength)],
        decoration: flInput(context),
      ),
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
    final head = BizHeader('coin', 'Thu chi', 'Sổ thu chi của ${s.company['name'] ?? ''} · ghi lại mỗi khi có tiền vào hoặc tiền ra', store: s);
    final pad = attBodyPad(context);
    if (!_moneyOn) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          head,
          Expanded(
            child: ListView(
              padding: pad,
              children: [
                BizPanel(
                  title: 'Đang tạm ẩn',
                  icon: 'lock',
                  child: Text('Phần thu chi đang tạm ẩn trong đợt chạy thử.', style: TextStyle(color: n.mut)),
                ),
              ],
            ),
          ),
        ],
      );
    }
    final vw = MediaQuery.sizeOf(context).width;
    final rows = _rows, all = _all;
    final month = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Ib('chevL', tip: 'Tháng trước', onTap: () => _shift(-1)),
        const SizedBox(width: 8),
        Flexible(child: Text(monthName(_month), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 22.5, fontWeight: FontWeight.w700, color: n.tx))),
        const SizedBox(width: 8),
        Ib('chevR', tip: 'Tháng sau', onTap: () => _shift(1)),
      ],
    );
    final csv = Btn('Tải Excel (CSV)', icon: 'download', iconSize: 15, small: true, onTap: rows == null || rows.isEmpty ? null : _csv);
    final body = <Widget>[
      // .row có flex-wrap: hẹp thì nút tải xuống dòng
      vw <= 760 ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [month, const SizedBox(height: 8), csv]) : Row(children: [Flexible(child: month), const SizedBox(width: 8), const Spacer(), csv]),
      const SizedBox(height: 14),
    ];
    if (_err != null) {
      body.add(webEmpty(context, _err!));
    } else if (rows == null || all == null) {
      body.add(webEmpty(context, 'Đang tải…'));
    } else {
      final tin = sumKind(rows, 'in'), tout = sumKind(rows, 'out'), net = tin - tout, bal = sumKind(all, 'in') - sumKind(all, 'out');
      final vs = (vw * .017).clamp(17.0, 24.0);
      body.add(
        bizGrid([
          KpiTile('Thu trong tháng', vnd(tin), color: n.good, valueSize: vs),
          KpiTile('Chi trong tháng', vnd(tout), color: n.bad, valueSize: vs),
          KpiTile('Còn lại tháng này', vnd(net), color: net >= 0 ? n.good : n.bad, valueSize: vs),
          KpiTile('Số dư đến cuối tháng', vnd(bal), color: bal >= 0 ? null : n.bad, valueSize: vs),
        ], kpiCols(context)),
      );
      body.add(SizedBox(height: vw > 1100 ? 0 : 16)); // web: .att-cols sát ngay dưới .kpis
      final form = _form(n, all);
      final list = _list(n, rows);
      body.add(
        vw > 1100
            ? LayoutBuilder(
                builder: (context, c) => Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: ((c.maxWidth - 16) / 2).clamp(300.0, 420.0), child: form),
                    const SizedBox(width: 16),
                    Expanded(child: list),
                  ],
                ),
              )
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [form, const SizedBox(height: 16), list]),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        head,
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView(padding: pad, children: body),
          ),
        ),
      ],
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
          hrSeg(
            context,
            const [('in', 'Tiền vào (thu)'), ('out', 'Tiền ra (chi)')],
            _kind,
            (v) => setState(() {
              _kind = v;
              _cat = null;
            }),
            expand: true,
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: flField(context, 'Số tiền (₫)', _amount, kb: TextInputType.number, fmt: [moneyFormatter])),
              const SizedBox(width: 8),
              Expanded(child: DayField('Ngày', _day, (v) => setState(() => _day = v ?? _day))),
            ],
          ),
          const SizedBox(height: 12),
          Fl('Hạng mục', FlSelect<String>(_cat!, [for (final c in cats) (c, c)], (v) => setState(() => _cat = v), key: ValueKey(_kind))),
          const SizedBox(height: 12),
          flField(context, 'Ghi chú (trả cho ai, mua gì)', _reason, max: 300),
          const SizedBox(height: 12),
          SuggestField(_project, 'Dự án (không bắt buộc)', {...all.map((r) => '${r['project'] ?? ''}').where((p) => p.isNotEmpty)}.toList()),
          const SizedBox(height: 12),
          Btn('Ghi vào sổ', kind: BtnKind.primary, block: true, onTap: _busy ? null : _save),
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
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Text('Tháng này chưa ghi khoản nào.', style: TextStyle(color: n.mut)),
            )
          : cashList(
              context,
              [
                for (final d in days) ...[
                  Padding(
                    padding: EdgeInsets.only(top: d == days.first ? 0 : 12, bottom: 6),
                    child: Text(
                      fmtDay(d).toUpperCase(),
                      style: TextStyle(fontWeight: FontWeight.w800, color: n.faint, fontSize: 11, letterSpacing: .66),
                    ),
                  ),
                  for (final r in rows.where((r) => r['day'] == d)) CashRowTile(r, key: ValueKey(r['id']), book: true, sourceExcel: 'nhập Excel', onDelete: r['source'] == 'contract' ? null : () => _del(r)),
                ],
              ],
            ),
    );
  }
}
