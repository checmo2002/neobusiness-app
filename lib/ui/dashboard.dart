import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'cash.dart';
import 'common.dart';
import 'requests.dart' show fmtDay, vnDay, vnd;

/// Ai thấy Dashboard (và Thu chi): quản trị viên hoặc người thuộc Ban lãnh đạo (canDash của web).
bool canDash(Store s) => s.me['isAdmin'] == true || s.departments.any((d) => d['id'] == s.me['deptId'] && d['kind'] == 'leadership');

String _deptName(Store s, int? id) => id == null ? 'Toàn công ty' : (s.departments.where((d) => d['id'] == id).firstOrNull?['name'] as String? ?? '');

/// Mục "Dashboard Chủ tịch": tab Tổng quan, và tab Dòng tiền + nhập Excel khi bật phần tiền.
class DashboardPage extends StatefulWidget {
  const DashboardPage(this.store, {super.key});
  final Store store;
  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  Store get s => widget.store;
  String _tab = 'overview';
  late int _year = int.parse(vnDay().substring(0, 4));
  Map? _d, _cash;
  String? _err;
  bool get _moneyOn => s.features['money'] != false;

  // form ghi tay ở tab Dòng tiền
  final _amount = TextEditingController(), _cat = TextEditingController(), _reason = TextEditingController(), _project = TextEditingController();
  String _kind = 'in';
  late String _day = vnDay();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_amount, _cat, _reason, _project]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _err = null);
    try {
      if (_tab == 'cash' && _moneyOn) {
        _cash = await s.api.get('/api/cash?from=$_year-01-01&to=$_year-12-31') as Map;
      } else {
        _d = await s.api.get('/api/dashboard?year=$_year') as Map;
      }
    } on ApiError catch (e) {
      _err = e.message;
    }
    if (mounted) setState(() {});
  }

  void _shiftYear(int k) {
    setState(() {
      _year += k;
      _d = null;
      _cash = null;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final tab = _tab == 'cash' && _moneyOn ? 'cash' : 'overview';
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final data = tab == 'cash' ? _cash : _d;
        final body = <Widget>[
          BizHeader(Icons.bar_chart, 'Dashboard Chủ tịch', '${s.company['name'] ?? ''} · tổng hợp ${_moneyOn ? 'dòng tiền, ' : ''}doanh số, tiến độ và nhân sự'),
          if (_moneyOn) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'overview', icon: Icon(Icons.bar_chart, size: 16), label: Text('Tổng quan')),
                  ButtonSegment(value: 'cash', icon: Icon(Icons.download, size: 16), label: Text('Dòng tiền và nhập Excel')),
                ],
                selected: {tab},
                onSelectionChanged: (v) {
                  setState(() => _tab = v.first);
                  _load();
                },
              ),
            ),
            const SizedBox(height: 14),
          ],
          if (!(data?['locked'] == true))
            Row(
              children: [
                IconButton(tooltip: 'Năm trước', onPressed: () => _shiftYear(-1), icon: const Icon(Icons.chevron_left)),
                Text('Năm $_year', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                IconButton(tooltip: 'Năm sau', onPressed: () => _shiftYear(1), icon: const Icon(Icons.chevron_right)),
              ],
            ),
          const SizedBox(height: 10),
          if (_err != null)
            Padding(
              padding: const EdgeInsets.all(30),
              child: Center(
                child: Text(_err!, style: TextStyle(color: n.mut)),
              ),
            )
          else if (data == null)
            const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (tab == 'cash')
            ..._cashTab(n, data, w)
          else if (data['locked'] == true)
            _upsell(n)
          else
            ..._overview(n, data, w),
        ];
        return RefreshIndicator(
          onRefresh: _load,
          child: ListView(padding: const EdgeInsets.all(20), children: body),
        );
      },
    );
  }

  Widget _upsell(Neo n) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 60, horizontal: 20),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          children: [
            Icon(Icons.bar_chart, size: 44, color: n.acc),
            const SizedBox(height: 8),
            const Text(
              'Dashboard Chủ tịch thuộc gói Cao cấp',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(
              'Tổng hợp dòng tiền nhập từ Excel, doanh số hợp đồng, tiến độ dự án, hiệu suất phòng ban và nhân sự trên một màn hình.',
              textAlign: TextAlign.center,
              style: TextStyle(color: n.mut),
            ),
            if (s.me['isAdmin'] == true) ...[const SizedBox(height: 12), FilledButton(onPressed: () => s.go('plan'), child: const Text('Xem các gói'))],
          ],
        ),
      ),
    ),
  );

  // ---------------------------------------------------------------- Tổng quan
  List<Widget> _overview(Neo n, Map d, double w) {
    final f = d['features'] as Map?;
    final mOn = f == null || f['money'] != false, aOn = f == null || f['attendance'] != false;
    final year = '${d['year']}', month = '${d['month']}';
    final cash = (d['cash'] as List).cast<Map>();
    final curIdx = int.parse(month.substring(5, 7)) - 1;
    final cm = year == month.substring(0, 4) ? cash[curIdx] : const {'in': 0, 'out': 0};
    num total(List l, String k) => l.fold<num>(0, (a, x) => a + ((x as Map)[k] as num));
    final net = (cm['in'] as num) - (cm['out'] as num);
    final ml = [for (var i = 1; i <= 12; i++) 'T$i'];
    String tip(int i) => 'Tháng ${i + 1}/$year';
    final c1 = seriesColor(context, 0), c2 = seriesColor(context, 1);

    final kpis = <Widget>[
      if (mOn) ...[
        KpiTile('Thu tháng ${curIdx + 1}', vndShort(cm['in'] as num)),
        KpiTile('Chi tháng ${curIdx + 1}', vndShort(cm['out'] as num)),
        KpiTile(
          'Chênh lệch tháng',
          vndShort(net),
          subWidget: net >= 0 ? StChip('Dương', n.good, icon: Icons.check) : StChip('Âm', n.bad, icon: Icons.warning_amber_rounded),
        ),
        KpiTile('Số dư luỹ kế', vndShort(d['balance'] as num), sub: 'đến hôm nay'),
      ],
      KpiTile('Doanh số ký $year', vndShort(d['signedValue'] as num), sub: '${d['signedCount']} hợp đồng'),
      KpiTile('Còn phải thu', vndShort(d['receivable'] as num), sub: 'từ hợp đồng đã ký'),
    ];
    final kcols = mOn ? (w >= 1200 ? 6 : (w >= 760 ? 3 : 2)) : (w >= 1000 ? 4 : 2);

    Widget empty(String t) => Text(t, style: TextStyle(color: n.mut));
    final plans = (d['plans'] as List).cast<Map>();
    final people = d['people'] as Map, ts = d['tasksSummary'] as Map;
    final panels = <(Widget, int)>[
      if (mOn) ...[
        (
          BizPanel(
            title: 'Dòng tiền theo tháng',
            extra: 'cả năm thu ${vndShort(total(cash, 'in'))}, chi ${vndShort(total(cash, 'out'))}',
            child: BarChart(
              labels: ml,
              tipLabel: tip,
              series: [
                ('Thu', c1, [for (final c in cash) c['in'] as num]),
                ('Chi', c2, [for (final c in cash) c['out'] as num]),
              ],
            ),
          ),
          2,
        ),
        (BizPanel(title: 'Chi nhiều nhất theo hạng mục', child: HBars(_catRows(d['outCats']), c2, total(d['outCats'] as List, 'sum'))), 1),
        (BizPanel(title: 'Nguồn thu', child: HBars(_catRows(d['inCats']), c1, total(d['inCats'] as List, 'sum'))), 1),
      ] else
        (
          BizPanel(
            title: 'Phần thu chi đang tạm ẩn',
            icon: Icons.lock_outline,
            child: empty('Trong đợt chạy thử, số liệu dòng tiền, sổ thu chi và lương được tạm ẩn. Chủ nền tảng bật lại ở Quản lý nền tảng → Cài đặt nền tảng.'),
          ),
          2,
        ),
      (
        BizPanel(
          title: 'Doanh số hợp đồng ký theo tháng',
          child: BarChart(labels: ml, tipLabel: tip, height: 180, series: [('Doanh số ký', c1, (d['sales'] as List).cast<num>())]),
        ),
        2,
      ),
      if (mOn) ...[
        (
          BizPanel(
            title: 'Khoản lớn tháng này',
            extra: 'kèm lý do',
            child: Column(
              children: [
                for (final r in (d['big'] as List).cast<Map>())
                  _BigRow(
                    lead: StChip(r['kind'] == 'in' ? 'Thu' : 'Chi', r['kind'] == 'in' ? n.good : n.bad, icon: r['kind'] == 'in' ? Icons.download : Icons.upload),
                    title: '${r['category']}',
                    sub: '${'${r['reason']}'.isEmpty ? '—' : r['reason']}${'${r['project']}'.isNotEmpty ? ' · ${r['project']}' : ''}',
                    value: vndShort(r['amount'] as num),
                  ),
                if ((d['big'] as List).isEmpty) empty('Chưa có khoản nào tháng này.'),
              ],
            ),
          ),
          1,
        ),
        (
          BizPanel(
            title: 'Dòng tiền theo dự án',
            child: Column(
              children: [
                for (final p in (d['projectsCash'] as List).cast<Map>())
                  _BigRow(
                    title: '${p['project']}',
                    sub: 'thu ${vndShort(p['in'] as num)} · chi ${vndShort(p['out'] as num)}',
                    value: vndShort((p['in'] as num) - (p['out'] as num)),
                    color: (p['in'] as num) - (p['out'] as num) >= 0 ? n.good : n.bad,
                  ),
                if ((d['projectsCash'] as List).isEmpty) empty('Ghi cột "Dự án" khi nhập Excel để xem ở đây.'),
              ],
            ),
          ),
          1,
        ),
      ],
      (
        BizPanel(
          title: 'Tiến độ dự án / kế hoạch',
          child: plans.isEmpty ? empty('Chưa có kế hoạch nào. Tạo ở mục Lịch và kế hoạch.') : Column(children: [for (final p in plans) _planRow(n, p, w < 600)]),
        ),
        2,
      ),
      (
        BizPanel(
          title: 'Hôm nay',
          child: bizGrid(
            [
              if (aOn) ...[_Mini('${people['present']}', '/ ${people['headcount']} đã chấm công'), _Mini('${people['late']}', 'đi muộn')] else _Mini('${people['headcount']}', 'nhân sự'),
              _Mini('${people['onLeave']}', 'nghỉ phép'),
              _Mini('${people['pendingRequests']}', 'đơn chờ duyệt'),
              _Mini('${ts['overdue']}', 'việc quá hạn'),
              _Mini('${ts['doneMonth']}', 'việc xong tháng này'),
            ],
            2,
            gap: 10,
          ),
        ),
        1,
      ),
      (BizPanel(title: 'Hiệu suất phòng ban', child: _depts(n, (d['depts'] as List).cast<Map>(), w < 600)), 2),
      (
        BizPanel(
          title: 'Đóng góp nhiều nhất tháng',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, x) in (d['top'] as List).cast<Map>().indexed)
                _BigRow(
                  lead: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 18,
                        child: Text(
                          '${i + 1}',
                          style: TextStyle(color: n.faint, fontWeight: FontWeight.w800),
                        ),
                      ),
                      Avatar(s, s.userById(x['userId'] as int), size: 26),
                    ],
                  ),
                  title: s.userById(x['userId'] as int).name,
                  value: '${x['points']} điểm',
                ),
              if ((d['top'] as List).isEmpty) empty('Chưa có.'),
              if ((d['reps'] as List).isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 14, 4, 4),
                  child: Text(
                    'Bán hàng giỏi nhất năm',
                    style: TextStyle(fontWeight: FontWeight.w800, color: n.mut, fontSize: 13),
                  ),
                ),
                for (final x in (d['reps'] as List).cast<Map>())
                  _BigRow(lead: Avatar(s, s.userById(x['userId'] as int), size: 26), title: s.userById(x['userId'] as int).name, sub: '${x['count']} hợp đồng', value: vndShort(x['value'] as num)),
              ],
            ],
          ),
        ),
        1,
      ),
    ];
    return [bizGrid(kpis, kcols), const SizedBox(height: 16), _packed(panels, w >= 1000 ? 3 : 1)];
  }

  List<(String, num, int)> _catRows(Object? l) => [for (final c in (l as List).cast<Map>()) ('${c['category']}', c['sum'] as num, c['count'] as int)];

  /// Xếp ô như CSS grid 3 cột (ô rộng 2 cột không vừa chỗ còn lại thì xuống hàng).
  Widget _packed(List<(Widget, int)> items, int cols) {
    if (cols == 1) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, x) in items.indexed) ...[if (i > 0) const SizedBox(height: 16), x.$1],
        ],
      );
    }
    final rows = <List<(Widget, int)>>[[]];
    var used = 0;
    for (final x in items) {
      if (used + x.$2 > cols) {
        rows.add([]);
        used = 0;
      }
      rows.last.add(x);
      used += x.$2;
    }
    return Column(
      children: [
        for (final (i, r) in rows.indexed) ...[
          if (i > 0) const SizedBox(height: 16),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (k, x) in r.indexed) ...[if (k > 0) const SizedBox(width: 16), Expanded(flex: x.$2, child: x.$1)],
                for (var k = r.fold<int>(0, (a, x) => a + x.$2); k < cols; k++) ...[const SizedBox(width: 16), const Expanded(child: SizedBox())],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _planRow(Neo n, Map p, bool narrow) {
    final tasks = p['tasks'] as int, done = p['tasksDone'] as int;
    final prog = tasks > 0 ? (done / tasks * 100).round() : (p['progress'] as num? ?? 0).round();
    final sub = '${_deptName(s, p['deptId'] as int?)}${p['dueDate'] != null ? ' · hạn ${fmtDay(p['dueDate'] as String)}' : ''}${tasks > 0 ? ' · $done/$tasks việc' : ''}';
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${p['title']}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
        Text(
          sub,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: n.mut, fontSize: 12),
        ),
      ],
    );
    final bar = ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(value: prog / 100, minHeight: 8, color: n.good, backgroundColor: n.card2),
    );
    final pct = SizedBox(
      width: 44,
      child: Text(
        '$prog%',
        textAlign: TextAlign.right,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
      ),
    );
    final tag = p['late'] == true
        ? StChip('Trễ', n.bad, icon: Icons.warning_amber_rounded)
        : p['status'] == 'done'
        ? StChip('Xong', n.good, icon: Icons.check)
        : null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: narrow
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: info),
                    pct,
                    if (tag != null) ...[const SizedBox(width: 8), tag],
                  ],
                ),
                const SizedBox(height: 6),
                bar,
              ],
            )
          : Row(
              children: [
                Expanded(flex: 13, child: info),
                const SizedBox(width: 12),
                Expanded(flex: 10, child: bar),
                const SizedBox(width: 12),
                pct,
                if (tag != null) ...[const SizedBox(width: 12), tag],
              ],
            ),
    );
  }

  /// Bảng hiệu suất phòng ban; điện thoại thì mỗi phòng một thẻ có nhãn.
  Widget _depts(Neo n, List<Map> ds, bool narrow) {
    const cols = [('Người', 'headcount'), ('Việc', 'total'), ('Xong', 'done'), ('Quá hạn', 'overdue'), ('Đúng hạn', 'onTime')];
    String val(Map x, String k) => k == 'onTime' ? (x[k] == null ? '—' : '${x[k]}%') : '${x[k]}';
    Color? col(Map x, String k) => k == 'overdue' && (x[k] as int) > 0 ? n.bad : null;
    if (narrow) {
      return Column(
        children: [
          for (final x in ds)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(10)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('${x['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 14,
                    runSpacing: 4,
                    children: [
                      for (final (l, k) in cols)
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: '$l ',
                                style: TextStyle(color: n.faint, fontSize: 12),
                              ),
                              TextSpan(
                                text: val(x, k),
                                style: TextStyle(fontWeight: FontWeight.w700, color: col(x, k)),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      );
    }
    final hs = TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .4, color: n.faint);
    Widget cell(String t, {bool num = true, TextStyle? st}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Text(t, textAlign: num ? TextAlign.right : TextAlign.left, style: st),
    );
    return Table(
      columnWidths: const {0: FlexColumnWidth(2.2)},
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: n.line)),
          ),
          children: [
            cell('PHÒNG BAN', num: false, st: hs),
            for (final (l, _) in cols) cell(l.toUpperCase(), st: hs),
          ],
        ),
        for (final x in ds)
          TableRow(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: n.line.withValues(alpha: .5))),
            ),
            children: [
              cell('${x['name']}', num: false),
              for (final (_, k) in cols)
                cell(
                  val(x, k),
                  st: TextStyle(color: col(x, k), fontFeatures: const [FontFeature.tabularFigures()]),
                ),
            ],
          ),
      ],
    );
  }

  // ---------------------------------------------------------------- Dòng tiền và nhập Excel
  Future<void> _import() async {
    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['xlsx', 'csv', 'xls']);
    if (picked.isEmpty || !mounted) return;
    final f = picked.first;
    final bytes = await f.readAsBytes();
    Future<Map> send(bool dry) async => await s.api.upload('/api/cash/import?name=${Uri.encodeQueryComponent(f.name)}${dry ? '&dry=1' : ''}', bytes) as Map;
    final Map p;
    try {
      p = await send(true);
    } on ApiError catch (e) {
      if (mounted) bizToast(context, e.message);
      return;
    }
    if (!mounted) return;
    final ok = await showDialog<bool>(context: context, builder: (_) => _ImportPreview(f.name, p));
    if (ok != true || !mounted) return;
    try {
      final r = await send(false);
      if (mounted) bizToast(context, 'Đã nhập ${r['count']} dòng');
      await _load();
    } on ApiError catch (e) {
      if (mounted) bizToast(context, e.message);
    }
  }

  void _template() => saveCsv(context, 'mau-so-thu-chi.csv', const [
    ['Ngày', 'Thu/Chi', 'Số tiền', 'Hạng mục', 'Lý do', 'Dự án'],
    ['01/11/2026', 'Thu', '250000000', 'Doanh thu', 'Khách A thanh toán đợt 1', 'Sao Mai'],
    ['05/11/2026', 'Chi', '30000000', 'Thuê văn phòng', 'Tiền thuê tháng 11', ''],
  ]);

  Future<void> _post(String path, [Map<String, dynamic>? body]) async {
    try {
      await s.api.post(path, body);
      if (mounted) bizToast(context, body == null ? 'Đã xoá' : 'Đã ghi');
      await _load();
    } on ApiError catch (e) {
      if (mounted) bizToast(context, e.message);
    }
  }

  Future<void> _saveManual() async {
    if (_amount.text.isEmpty) return bizToast(context, 'Nhập số tiền');
    setState(() => _busy = true);
    await _post('/api/cash', {'day': _day, 'kind': _kind, 'amount': _amount.text, 'category': _cat.text, 'reason': _reason.text, 'project': _project.text});
    _amount.clear();
    _cat.clear();
    _reason.clear();
    _project.clear();
    if (mounted) setState(() => _busy = false);
  }

  List<Widget> _cashTab(Neo n, Map c, double w) {
    final rows = (c['rows'] as List).cast<Map>(), batches = (c['batches'] as List).cast<Map>();
    Widget sub(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(0, 16, 0, 8),
      child: Text(
        t,
        style: TextStyle(fontWeight: FontWeight.w800, color: n.mut, fontSize: 13),
      ),
    );
    final left = BizPanel(
      title: 'Nhập từ Excel',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(
            TextSpan(
              children: const [
                TextSpan(text: 'Tệp .xlsx hoặc .csv có dòng tiêu đề gồm '),
                TextSpan(
                  text: 'Ngày',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(text: ', '),
                TextSpan(
                  text: 'Số tiền',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(text: ' và '),
                TextSpan(
                  text: 'Thu/Chi',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(text: ' (hoặc hai cột Thu, Chi); thêm Hạng mục, Lý do, Dự án nếu có. Xem trước rồi mới lưu.'),
              ],
            ),
            style: TextStyle(color: n.mut, fontSize: 13),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(onPressed: _import, icon: const Icon(Icons.upload, size: 16), label: const Text('Chọn tệp Excel')),
              OutlinedButton.icon(onPressed: _template, icon: const Icon(Icons.download, size: 16), label: const Text('Tải tệp mẫu')),
            ],
          ),
          if (batches.isNotEmpty) ...[
            sub('Các lần nhập'),
            for (final b in batches)
              Container(
                key: ValueKey('b${b['id']}'),
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
                decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(10)),
                child: Row(
                  children: [
                    Icon(Icons.folder_outlined, size: 14, color: n.mut),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '${b['name']}',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            TextSpan(text: ' · ${b['rows']} dòng · ${b['by']} · ${_date(b['at'] as int)}'),
                          ],
                        ),
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    SureTap(
                      hint: 'Bấm lần nữa để xoá toàn bộ dòng của lần nhập này',
                      onConfirm: () => _post('/api/cash/batches/${b['id']}/delete'),
                      builder: (sure, tap) => TextButton(
                        onPressed: tap,
                        style: TextButton.styleFrom(foregroundColor: sure ? n.bad : null),
                        child: const Text('Hoàn tác'),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          sub('Ghi tay một khoản'),
          Row(
            children: [
              Expanded(child: DayField('Ngày', _day, (v) => setState(() => _day = v ?? _day))),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _kind,
                  decoration: const InputDecoration(labelText: 'Loại'),
                  items: const [
                    DropdownMenuItem(value: 'in', child: Text('Thu')),
                    DropdownMenuItem(value: 'out', child: Text('Chi')),
                  ],
                  onChanged: (v) => setState(() => _kind = v!),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _amount,
                  keyboardType: TextInputType.number,
                  inputFormatters: [moneyFormatter],
                  decoration: const InputDecoration(labelText: 'Số tiền'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(child: SuggestField(_cat, 'Hạng mục', {...rows.map((r) => '${r['category']}')}.toList(), maxLength: 80)),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reason,
            inputFormatters: [LengthLimitingTextInputFormatter(300)],
            decoration: const InputDecoration(labelText: 'Lý do'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _project,
            inputFormatters: [LengthLimitingTextInputFormatter(120)],
            decoration: const InputDecoration(labelText: 'Dự án (không bắt buộc)'),
          ),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: _busy ? null : _saveManual, child: const Text('Ghi')),
        ],
      ),
    );
    final right = BizPanel(
      title: 'Sổ thu chi năm $_year · ${rows.length} khoản',
      child: rows.isEmpty
          ? Text('Chưa có khoản nào.', style: TextStyle(color: n.mut))
          : Column(
              children: [for (final r in rows) CashRowTile(r, key: ValueKey(r['id']), showDay: true, onDelete: r['source'] == 'contract' ? null : () => _post('/api/cash/${r['id']}/delete'))],
            ),
    );
    return [
      w >= 900
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 400, child: left),
                const SizedBox(width: 16),
                Expanded(child: right),
              ],
            )
          : Column(children: [left, const SizedBox(height: 16), right]),
    ];
  }

  static String _date(int ms) {
    final t = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${t.day}/${t.month}/${t.year}';
  }
}

/// Xem trước tệp nhập: số dòng, tổng thu / chi, dòng bị bỏ qua; bấm Lưu mới ghi.
class _ImportPreview extends StatelessWidget {
  const _ImportPreview(this.name, this.p);
  final String name;
  final Map p;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final errors = (p['errors'] as List).cast<Map>();
    final count = p['count'] as int;
    final totals = p['totals'] as Map;
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.upload, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text('Xem trước: $name', overflow: TextOverflow.ellipsis)),
        ],
      ),
      content: SizedBox(
        width: 640,
        child: ListView(
          shrinkWrap: true,
          children: [
            Text.rich(
              TextSpan(
                children: [
                  const TextSpan(text: 'Đọc được '),
                  TextSpan(
                    text: '$count',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const TextSpan(text: ' dòng · thu '),
                  TextSpan(
                    text: vnd(totals['in'] as num),
                    style: TextStyle(fontWeight: FontWeight.w700, color: n.good),
                  ),
                  const TextSpan(text: ' · chi '),
                  TextSpan(
                    text: vnd(totals['out'] as num),
                    style: TextStyle(fontWeight: FontWeight.w700, color: n.bad),
                  ),
                  if (errors.isNotEmpty)
                    TextSpan(
                      text: ' · ${errors.length} dòng bỏ qua',
                      style: TextStyle(color: n.bad),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            for (final r in (p['preview'] as List).cast<Map>()) CashRowTile(r, showDay: true, signed: false),
            if (errors.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('Dòng bị bỏ qua', style: TextStyle(color: n.bad)),
                children: [
                  for (final x in errors)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text('Dòng ${x['line']}: ${x['error']}', style: TextStyle(color: n.faint, fontSize: 13)),
                    ),
                ],
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Huỷ')),
        FilledButton(onPressed: count > 0 ? () => Navigator.pop(context, true) : null, child: Text('Lưu $count dòng')),
      ],
    );
  }
}

/// Dòng danh sách nhỏ (.bigr).
class _BigRow extends StatelessWidget {
  const _BigRow({this.lead, required this.title, this.sub, required this.value, this.color});
  final Widget? lead;
  final String title, value;
  final String? sub;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: n.line.withValues(alpha: .5))),
      ),
      child: Row(
        children: [
          if (lead != null) ...[lead!, const SizedBox(width: 10)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
                if (sub != null)
                  Text(
                    sub!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: n.mut, fontSize: 12),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: color, fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ],
      ),
    );
  }
}

/// Ô nhỏ trong khung "Hôm nay".
class _Mini extends StatelessWidget {
  const _Mini(this.value, this.label);
  final String value, label;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
          Text(label, style: TextStyle(color: n.mut, fontSize: 12)),
        ],
      ),
    );
  }
}

/// Thanh ngang theo hạng mục (.hbars): nhãn · thanh · số tiền; chạm / rê để xem chi tiết.
class HBars extends StatelessWidget {
  const HBars(this.rows, this.color, this.total, {super.key});
  final List<(String, num, int)> rows;
  final Color color;
  final num total;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    if (rows.isEmpty) return Text('Chưa có dữ liệu.', style: TextStyle(color: n.mut));
    final max = rows.map((r) => r.$2).fold<num>(1, math.max);
    return Column(
      children: [
        for (final (l, v, cnt) in rows)
          Tooltip(
            triggerMode: TooltipTriggerMode.tap,
            message: '$l\n${vnd(v)}${total > 0 ? ' · ${(v / total * 100).round()}%' : ''}${cnt > 0 ? ' · $cnt khoản' : ''}',
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 120,
                    child: Text(l, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Container(
                      height: 10,
                      alignment: Alignment.centerLeft,
                      decoration: BoxDecoration(
                        color: n.tx.withValues(alpha: .05),
                        borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)),
                      ),
                      child: FractionallySizedBox(
                        widthFactor: math.max(1.5, v / max * 100) / 100,
                        child: Container(
                          decoration: BoxDecoration(
                            color: color,
                            borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 64,
                    child: Text(
                      vndShort(v),
                      textAlign: TextAlign.right,
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Biểu đồ cột theo tháng (một hoặc nhiều dãy), vẽ tay như barChart của web; chạm / rê từng tháng để xem số.
class BarChart extends StatelessWidget {
  const BarChart({super.key, required this.labels, required this.series, this.height = 220, required this.tipLabel});
  final List<String> labels;
  final List<(String, Color, List<num>)> series;
  final double height;
  final String Function(int) tipLabel;

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final g = _BarPainter(labels, series, n.line, n.faint);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (series.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(
              spacing: 14,
              children: [
                for (final (name, c, _) in series)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3)),
                      ),
                      const SizedBox(width: 6),
                      Text(name, style: TextStyle(fontSize: 12, color: n.mut)),
                    ],
                  ),
              ],
            ),
          ),
        SizedBox(
          height: height,
          child: Semantics(
            label: series.map((x) => x.$1).join(', '),
            child: Stack(
              children: [
                Positioned.fill(child: CustomPaint(painter: g)),
                Positioned.fill(
                  left: _BarPainter.l,
                  right: _BarPainter.r,
                  top: _BarPainter.tp,
                  bottom: _BarPainter.bt,
                  child: Row(
                    children: [
                      for (var i = 0; i < labels.length; i++)
                        Expanded(
                          child: Tooltip(
                            triggerMode: TooltipTriggerMode.tap,
                            message: [tipLabel(i), for (final (name, _, v) in series) '$name: ${vnd(i < v.length ? v[i] : 0)}'].join('\n'),
                            child: const SizedBox.expand(),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.labels, this.series, this.grid, this.text);
  final List<String> labels;
  final List<(String, Color, List<num>)> series;
  final Color grid, text;
  static const l = 52.0, r = 8.0, tp = 10.0, bt = 24.0;

  /// Bước lưới "đẹp" (1, 2, 2.5, 5, 10 × 10^k) và đỉnh trục, giống web.
  static (double, double) scale(num maxV) {
    final max = math.max(1.0, maxV.toDouble());
    final raw = max / 4;
    final p = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
    final step = [1, 2, 2.5, 5, 10].map((k) => k * p).firstWhere((v) => v >= raw, orElse: () => 10 * p);
    return (step, step * (max / step).ceil());
  }

  void _text(Canvas c, String s, Offset at, TextAlign align) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(color: text, fontSize: 11),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = align == TextAlign.right ? at.dx - tp.width : (align == TextAlign.center ? at.dx - tp.width / 2 : at.dx);
    tp.paint(c, Offset(dx, at.dy - tp.height + 3));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final (step, top) = scale(series.expand((s) => s.$3).fold<num>(0, math.max));
    double y(num v) => tp + (h - tp - bt) * (1 - v / top);
    final line = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var v = 0.0; v <= top + 1e-9; v += step) {
      canvas.drawLine(Offset(l, y(v)), Offset(w - r, y(v)), line);
      _text(canvas, vndShort(v), Offset(l - 6, y(v) + 4), TextAlign.right);
    }
    final n = labels.length, k = series.length;
    final band = (w - l - r) / n;
    const gap = 2.0;
    final bw = math.max(1.0, math.min(18.0, (band * .7 - gap * (k - 1)) / k));
    for (var i = 0; i < n; i++) {
      final x0 = l + band * i + (band - (bw * k + gap * (k - 1))) / 2;
      for (var j = 0; j < k; j++) {
        final vals = series[j].$3;
        final v = i < vals.length ? vals[i] : 0;
        final bh = math.max(0.0, y(0) - y(v));
        if (bh <= 0) continue;
        final x = x0 + j * (bw + gap);
        final rad = Radius.circular(math.min(4, math.min(bw / 2, bh)));
        canvas.drawRRect(RRect.fromRectAndCorners(Rect.fromLTRB(x, y(v), x + bw, y(0)), topLeft: rad, topRight: rad), Paint()..color = series[j].$2);
      }
      _text(canvas, labels[i], Offset(l + band * i + band / 2, h - 6), TextAlign.center);
    }
  }

  @override
  bool shouldRepaint(_BarPainter o) => o.series != series || o.grid != grid || o.text != text;
}
