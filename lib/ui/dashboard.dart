import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'cash.dart';
import 'common.dart';
import 'daily_kit.dart';
import 'icons.dart';
import 'jobs.dart' show HrTabs;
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
    final data = tab == 'cash' ? _cash : _d;
    final body = <Widget>[
      if (!(data?['locked'] == true) && tab == 'overview') ...[
        Row(
          children: [
            Ib('chevL', tip: 'Năm trước', onTap: () => _shiftYear(-1)),
            const SizedBox(width: 8),
            Text('Năm $_year', style: TextStyle(fontSize: 22.5, fontWeight: FontWeight.w700, color: n.tx)),
            const SizedBox(width: 8),
            Ib('chevR', tip: 'Năm sau', onTap: () => _shiftYear(1)),
          ],
        ),
        const SizedBox(height: 14),
      ],
      if (_err != null)
        webEmpty(context, _err!)
      else if (data == null)
        webEmpty(context, 'Đang tải…')
      else if (tab == 'cash')
        ..._cashTab(n, data)
      else if (data['locked'] == true)
        _upsell(n)
      else
        ..._overview(n, data),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BizHeader('chart', 'Dashboard Chủ tịch', '${s.company['name'] ?? ''} · tổng hợp ${_moneyOn ? 'dòng tiền, ' : ''}doanh số, tiến độ và nhân sự', store: s),
        HrTabs([('overview', 'Tổng quan', 'chart'), if (_moneyOn) ('cash', 'Dòng tiền và nhập Excel', 'download')], tab, (v) {
          setState(() => _tab = v);
          _load();
        }, pad: 24),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView(key: ValueKey(tab), padding: attBodyPad(context), children: body), // đổi thẻ thì cuộn về đầu như web
          ),
        ),
      ],
    );
  }

  Widget _upsell(Neo n) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 70, horizontal: 20),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          children: [
            NeoIcon('chart', size: 44, color: n.acc),
            const SizedBox(height: 8),
            Text(
              'Dashboard Chủ tịch thuộc gói Cao cấp',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 22.5, fontWeight: FontWeight.w700, color: n.tx),
            ),
            const SizedBox(height: 8),
            Text(
              'Tổng hợp dòng tiền nhập từ Excel, doanh số hợp đồng, tiến độ dự án, hiệu suất phòng ban và nhân sự trên một màn hình.',
              textAlign: TextAlign.center,
              style: TextStyle(color: n.mut),
            ),
            if (s.me['isAdmin'] == true) ...[const SizedBox(height: 8), Btn('Xem các gói', kind: BtnKind.primary, onTap: () => s.go('plan'))],
          ],
        ),
      ),
    ),
  );

  // ---------------------------------------------------------------- Tổng quan
  /// .panel trong .dgrid: tiêu đề 16px cách 12.
  Widget _p(String title, Widget child, {String? extra, Object? icon}) => BizPanel(title: title, extra: extra, icon: icon, titleSize: 16, titleGap: 12, child: child);

  List<Widget> _overview(Neo n, Map d) {
    final vw = MediaQuery.sizeOf(context).width;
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
        KpiTile('Thu tháng ${curIdx + 1}', vndShort(cm['in'] as num), sub: ''),
        KpiTile('Chi tháng ${curIdx + 1}', vndShort(cm['out'] as num), sub: ''),
        KpiTile('Chênh lệch tháng', vndShort(net), subWidget: net >= 0 ? StChip('Dương', n.good, icon: 'check') : StChip('Âm', n.bad, icon: 'alert')),
        KpiTile('Số dư luỹ kế', vndShort(d['balance'] as num), sub: 'đến hôm nay'),
      ],
      KpiTile('Doanh số ký $year', vndShort(d['signedValue'] as num), sub: '${d['signedCount']} hợp đồng'),
      KpiTile('Còn phải thu', vndShort(d['receivable'] as num), sub: 'từ hợp đồng đã ký'),
    ];
    // ít thẻ hơn số cột thì thẻ giãn hết hàng (không để trống nửa phải)
    final kcols = math.min(kpis.length, vw <= 760 ? 2 : (vw > 1200 ? 6 : 3));

    Widget empty(String t) => Text(t, style: TextStyle(color: n.mut));
    final plans = (d['plans'] as List).cast<Map>();
    final people = d['people'] as Map, ts = d['tasksSummary'] as Map;
    final narrow = vw <= 760;
    final panels = <(Widget, int)>[
      if (mOn) ...[
        (
          _p(
            'Dòng tiền theo tháng',
            extra: 'cả năm thu ${vndShort(total(cash, 'in'))}, chi ${vndShort(total(cash, 'out'))}',
            BarChart(
              labels: ml,
              tipLabel: tip,
              empty: 'Chưa có khoản thu chi nào.',
              series: [
                ('Thu', c1, [for (final c in cash) c['in'] as num]),
                ('Chi', c2, [for (final c in cash) c['out'] as num]),
              ],
            ),
          ),
          2,
        ),
        (_p('Chi nhiều nhất theo hạng mục', HBars(_catRows(d['outCats']), c2, total(d['outCats'] as List, 'sum'))), 1),
        (_p('Nguồn thu', HBars(_catRows(d['inCats']), c1, total(d['inCats'] as List, 'sum'))), 1),
      ] else
        (
          BizPanel(
            title: 'Phần thu chi đang tạm ẩn',
            icon: 'lock',
            titleSize: 16,
            titleGap: 12,
            child: empty('Trong đợt chạy thử, số liệu dòng tiền, sổ thu chi và lương được tạm ẩn. Chủ nền tảng bật lại ở Quản lý nền tảng → Cài đặt nền tảng.'),
          ),
          2,
        ),
      (_p('Doanh số hợp đồng ký theo tháng', BarChart(labels: ml, tipLabel: tip, height: 180, empty: 'Chưa có hợp đồng', series: [('Doanh số ký', c1, (d['sales'] as List).cast<num>())])), 2),
      if (mOn) ...[
        (
          _p(
            'Khoản lớn tháng này',
            extra: 'kèm lý do',
            _bigList([
              for (final r in (d['big'] as List).cast<Map>())
                _BigRow(
                  lead: StChip(r['kind'] == 'in' ? 'Thu' : 'Chi', r['kind'] == 'in' ? n.good : n.bad, icon: r['kind'] == 'in' ? 'download' : 'upload'),
                  title: '${r['category']}',
                  sub: '${'${r['reason']}'.isEmpty ? '—' : r['reason']}${'${r['project']}'.isNotEmpty ? ' · ${r['project']}' : ''}',
                  value: vndShort(r['amount'] as num),
                ),
            ], 'Chưa có khoản nào tháng này.'),
          ),
          1,
        ),
        (
          _p(
            'Dòng tiền theo dự án',
            _bigList([
              for (final p in (d['projectsCash'] as List).cast<Map>())
                _BigRow(
                  title: '${p['project']}',
                  sub: 'thu ${vndShort(p['in'] as num)} · chi ${vndShort(p['out'] as num)}',
                  value: vndShort((p['in'] as num) - (p['out'] as num)),
                  color: (p['in'] as num) - (p['out'] as num) >= 0 ? n.good : n.bad,
                ),
            ], 'Ghi cột "Dự án" khi nhập Excel để xem ở đây.'),
          ),
          1,
        ),
      ],
      (
        _p(
          'Tiến độ dự án / kế hoạch',
          plans.isEmpty
              ? Padding(padding: const EdgeInsets.symmetric(vertical: 11), child: empty('Chưa có kế hoạch nào. Tạo ở mục Lịch và kế hoạch.'))
              : Column(
                  children: [
                    for (final (i, p) in plans.indexed) ...[if (i > 0) const SizedBox(height: 10), _planRow(n, p, narrow)],
                  ],
                ),
        ),
        2,
      ),
      (
        _p(
          'Hôm nay',
          bizGrid(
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
      (_p('Hiệu suất phòng ban', _depts(n, (d['depts'] as List).cast<Map>())), 2),
      (
        _p(
          'Đóng góp nhiều nhất tháng',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _bigList([
                for (final (i, x) in (d['top'] as List).cast<Map>().indexed)
                  _BigRow(
                    lead: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${i + 1}', style: TextStyle(color: n.faint, fontWeight: FontWeight.w800, fontSize: 13)),
                        const SizedBox(width: 10),
                        Avatar(s, s.userById(x['userId'] as int), size: 26),
                      ],
                    ),
                    title: s.userById(x['userId'] as int).name,
                    value: '${x['points']} điểm',
                  ),
              ], 'Chưa có.'),
              if ((d['reps'] as List).isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 12, 0, 6),
                  child: Text('BÁN HÀNG GIỎI NHẤT NĂM', style: TextStyle(fontWeight: FontWeight.w800, color: n.faint, fontSize: 11, letterSpacing: .66)),
                ),
                _bigList([
                  for (final x in (d['reps'] as List).cast<Map>())
                    _BigRow(lead: Avatar(s, s.userById(x['userId'] as int), size: 26), title: s.userById(x['userId'] as int).name, sub: '${x['count']} hợp đồng', value: vndShort(x['value'] as num)),
                ], ''),
              ],
            ],
          ),
        ),
        1,
      ),
    ];
    return [bizGrid(kpis, kcols), const SizedBox(height: 16), _packed(panels, vw > 1200 ? 3 : 1)];
  }

  /// .big-list: các dòng cách 4px, dòng cuối không kẻ.
  Widget _bigList(List<_BigRow> rows, String empty) => rows.isEmpty
      ? (empty.isEmpty ? const SizedBox.shrink() : Padding(padding: const EdgeInsets.symmetric(vertical: 11), child: Text(empty, style: TextStyle(color: context.neo.mut))))
      : Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, r) in rows.indexed) ...[if (i > 0) const SizedBox(height: 4), i == rows.length - 1 ? r.last() : r],
          ],
        );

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
    // cột lưới = (rộng − 2 khe) / 3; ô rộng 2 cột = 2 cột + 1 khe (như CSS grid, không chia theo flex)
    return LayoutBuilder(
      builder: (context, c) {
        final col = (c.maxWidth - 16 * (cols - 1)) / cols;
        return Column(
          children: [
            for (final (i, r) in rows.indexed) ...[
              if (i > 0) const SizedBox(height: 16),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (k, x) in r.indexed) ...[if (k > 0) const SizedBox(width: 16), SizedBox(width: col * x.$2 + 16 * (x.$2 - 1), child: x.$1)],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  /// .pp: tên + dòng phụ · thanh .tk-bar.big · % · nhãn Trễ / Xong (điện thoại: thanh xuống dòng).
  Widget _planRow(Neo n, Map p, bool narrow) {
    final tasks = p['tasks'] as int, done = p['tasksDone'] as int;
    final prog = tasks > 0 ? (done / tasks * 100).round() : (p['progress'] as num? ?? 0).round();
    final sub = '${_deptName(s, p['deptId'] as int?)}${p['dueDate'] != null ? ' · hạn ${fmtDay(p['dueDate'] as String)}' : ''}${tasks > 0 ? ' · $done/$tasks việc' : ''}';
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${p['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: n.tx)),
        Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: n.mut, fontSize: 11)),
      ],
    );
    final bar = Container(
      height: 8,
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(color: n.tx.withValues(alpha: .10), borderRadius: BorderRadius.circular(4)),
      child: FractionallySizedBox(
        widthFactor: (prog / 100).clamp(0.0, 1.0),
        child: Container(decoration: BoxDecoration(color: n.acc, borderRadius: BorderRadius.circular(4))),
      ),
    );
    final pct = SizedBox(
      width: 44,
      child: Text('$prog%', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: n.tx)),
    );
    final tag = p['late'] == true
        ? StChip('Trễ', n.bad, icon: 'alert')
        : p['status'] == 'done'
        ? StChip('Xong', n.good, icon: 'check')
        : null;
    if (narrow) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: info),
              const SizedBox(width: 12),
              pct,
              if (tag != null) ...[const SizedBox(width: 12), tag],
            ],
          ),
          const SizedBox(height: 12),
          bar,
        ],
      );
    }
    return Row(
      children: [
        Expanded(flex: 13, child: info),
        const SizedBox(width: 12),
        Expanded(flex: 10, child: bar),
        const SizedBox(width: 12),
        pct,
        if (tag != null) ...[const SizedBox(width: 12), tag],
      ],
    );
  }

  /// Bảng .dtab hiệu suất phòng ban (chữ 13; tiêu đề 11 chữ hoa).
  Widget _depts(Neo n, List<Map> ds) {
    const cols = [('Người', 'headcount'), ('Việc', 'total'), ('Xong', 'done'), ('Quá hạn', 'overdue'), ('Đúng hạn', 'onTime')];
    String val(Map x, String k) => k == 'onTime' ? (x[k] == null ? '—' : '${x[k]}%') : '${x[k]}';
    Color col(Map x, String k) => k == 'overdue' && (x[k] as int) > 0 ? n.bad : n.tx;
    final hs = TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: .44, color: n.faint);
    Widget th(String t, {bool num = true}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Text(t.toUpperCase(), textAlign: num ? TextAlign.right : TextAlign.left, style: hs),
    );
    Widget td(String t, {bool num = true, Color? c}) => Padding(
      padding: const EdgeInsets.all(8),
      child: Text(t, textAlign: num ? TextAlign.right : TextAlign.left, style: TextStyle(fontSize: 13, color: c ?? n.tx, fontFeatures: const [FontFeature.tabularFigures()])),
    );
    return Table(
      defaultColumnWidth: const IntrinsicColumnWidth(flex: 1),
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: n.line))),
          children: [
            th('Phòng ban', num: false),
            for (final (l, _) in cols) th(l),
          ],
        ),
        for (final x in ds)
          TableRow(
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: n.line.withValues(alpha: .5)))),
            children: [
              td('${x['name']}', num: false),
              for (final (_, k) in cols) td(val(x, k), c: col(x, k)),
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
    final ok = await showWebModal<bool>(context, builder: (_) => _ImportPreview(f.name, p));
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

  List<Widget> _cashTab(Neo n, Map c) {
    final rows = (c['rows'] as List).cast<Map>(), batches = (c['batches'] as List).cast<Map>();
    Widget sub(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 6),
      child: Text(t.toUpperCase(), style: TextStyle(fontWeight: FontWeight.w800, color: n.faint, fontSize: 11, letterSpacing: .66)),
    );
    const b = TextStyle(fontWeight: FontWeight.w700);
    final left = BizPanel(
      title: 'Nhập từ Excel',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(
            const TextSpan(
              children: [
                TextSpan(text: 'Tệp .xlsx hoặc .csv có dòng tiêu đề gồm '),
                TextSpan(text: 'Ngày', style: b),
                TextSpan(text: ', '),
                TextSpan(text: 'Số tiền', style: b),
                TextSpan(text: ' và '),
                TextSpan(text: 'Thu/Chi', style: b),
                TextSpan(text: ' (hoặc hai cột '),
                TextSpan(text: 'Thu', style: b),
                TextSpan(text: ', '),
                TextSpan(text: 'Chi', style: b),
                TextSpan(text: '); thêm '),
                TextSpan(text: 'Hạng mục', style: b),
                TextSpan(text: ', '),
                TextSpan(text: 'Lý do', style: b),
                TextSpan(text: ', '),
                TextSpan(text: 'Dự án', style: b),
                TextSpan(text: ' nếu có. Xem trước rồi mới lưu.'),
              ],
            ),
            style: TextStyle(color: n.mut, fontSize: 13),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Btn('Chọn tệp Excel', kind: BtnKind.primary, icon: 'upload', iconSize: 15, onTap: _import),
              Btn('Tải tệp mẫu', icon: 'download', iconSize: 15, onTap: _template),
            ],
          ),
          if (batches.isNotEmpty) ...[
            sub('Các lần nhập'),
            for (final bt in batches)
              Container(
                key: ValueKey('b${bt['id']}'),
                margin: const EdgeInsets.only(bottom: 4),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(10)),
                child: Row(
                  children: [
                    NeoIcon('folder', size: 14, color: n.tx),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: '${bt['name']}', style: b),
                            TextSpan(text: ' · ${bt['rows']} dòng · ${bt['by']} · ${_date(bt['at'] as int)}'),
                          ],
                        ),
                        style: TextStyle(fontSize: 13, color: n.tx),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SureTap(
                      hint: 'Bấm lần nữa để xoá toàn bộ dòng của lần nhập này',
                      onConfirm: () => _post('/api/cash/batches/${bt['id']}/delete'),
                      builder: (sure, tap) => Btn('Hoàn tác', small: true, kind: sure ? BtnKind.danger : BtnKind.normal, onTap: tap),
                    ),
                  ],
                ),
              ),
          ],
          sub('Ghi tay một khoản'),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: DayField('Ngày', _day, (v) => setState(() => _day = v ?? _day))),
              const SizedBox(width: 8),
              Expanded(child: Fl('Loại', FlSelect<String>(_kind, const [('in', 'Thu'), ('out', 'Chi')], (v) => setState(() => _kind = v!)))),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: flField(context, 'Số tiền', _amount, kb: TextInputType.number, fmt: [moneyFormatter])),
              const SizedBox(width: 8),
              Expanded(child: SuggestField(_cat, 'Hạng mục', {...rows.map((r) => '${r['category']}')}.toList(), maxLength: 80)),
            ],
          ),
          const SizedBox(height: 12),
          flField(context, 'Lý do', _reason, max: 300),
          const SizedBox(height: 12),
          flField(context, 'Dự án (không bắt buộc)', _project, max: 120),
          const SizedBox(height: 12),
          Btn('Ghi', block: true, onTap: _busy ? null : _saveManual),
        ],
      ),
    );
    final right = BizPanel(
      title: 'Sổ thu chi năm $_year · ${rows.length} khoản',
      child: rows.isEmpty
          ? Padding(padding: const EdgeInsets.symmetric(vertical: 11), child: Text('Chưa có khoản nào.', style: TextStyle(color: n.mut)))
          : cashList(context, [for (final r in rows) CashRowTile(r, key: ValueKey(r['id']), showDay: true, onDelete: r['source'] == 'contract' ? null : () => _post('/api/cash/${r['id']}/delete'))]),
    );
    return [
      MediaQuery.sizeOf(context).width > 1100
          ? LayoutBuilder(
              builder: (context, c) => Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: ((c.maxWidth - 16) / 2).clamp(300.0, 420.0), child: left),
                  const SizedBox(width: 16),
                  Expanded(child: right),
                ],
              ),
            )
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [left, const SizedBox(height: 16), right]),
    ];
  }

  static String _date(int ms) => dayMonth(DateTime.fromMillisecondsSinceEpoch(ms));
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
    return ModalBody(
      title: 'Xem trước: $name',
      icon: 'upload',
      children: [
        const SizedBox(height: 12),
        Text.rich(
          TextSpan(
            children: [
              const TextSpan(text: 'Đọc được '),
              TextSpan(text: '$count', style: const TextStyle(fontWeight: FontWeight.w700)),
              const TextSpan(text: ' dòng · thu '),
              TextSpan(text: vnd(totals['in'] as num), style: TextStyle(fontWeight: FontWeight.w700, color: n.good)),
              const TextSpan(text: ' · chi '),
              TextSpan(text: vnd(totals['out'] as num), style: TextStyle(fontWeight: FontWeight.w700, color: n.bad)),
              if (errors.isNotEmpty) TextSpan(text: ' · ${errors.length} dòng bỏ qua', style: TextStyle(color: n.bad)),
            ],
          ),
          style: TextStyle(color: n.tx),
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
        formActions([
          Btn('Huỷ', onTap: () => Navigator.pop(context, false)),
          Btn('Lưu $count dòng', kind: BtnKind.primary, onTap: count > 0 ? () => Navigator.pop(context, true) : null),
        ]),
      ],
    );
  }
}

/// Dòng danh sách nhỏ .bigr (đệm 7 4, chữ 13, kẻ dưới mờ; dòng cuối không kẻ).
class _BigRow extends StatelessWidget {
  const _BigRow({this.lead, required this.title, this.sub, required this.value, this.color, this.line = true});
  final Widget? lead;
  final String title, value;
  final String? sub;
  final Color? color;
  final bool line;
  _BigRow last() => _BigRow(lead: lead, title: title, sub: sub, value: value, color: color, line: false);
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
      decoration: BoxDecoration(border: line ? Border(bottom: BorderSide(color: n.line.withValues(alpha: .5))) : null),
      child: Row(
        children: [
          if (lead != null) ...[lead!, const SizedBox(width: 10)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: n.tx)),
                if (sub != null) Text(sub!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: n.mut, fontSize: 11)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(value, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: color ?? n.tx, fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      ),
    );
  }
}

/// Ô nhỏ trong khung "Hôm nay" (.today-p div).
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
          Text(value, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: n.tx, height: 1.25)),
          Text(label, style: TextStyle(color: n.mut, fontSize: 12)),
        ],
      ),
    );
  }
}

/// Thanh ngang theo hạng mục (.hbars): nhãn (≤130) · thanh cao 10 · số tiền (70); chạm / rê để xem chi tiết.
class HBars extends StatelessWidget {
  const HBars(this.rows, this.color, this.total, {super.key});
  final List<(String, num, int)> rows;
  final Color color;
  final num total;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    if (rows.isEmpty) return Padding(padding: const EdgeInsets.symmetric(vertical: 11), child: Text('Chưa có dữ liệu.', style: TextStyle(color: n.mut)));
    final max = rows.map((r) => r.$2).fold<num>(1, math.max);
    // grid-template-columns: minmax(0,130px) 1fr 70px; gap 10 (không dùng LayoutBuilder: khung nằm trong IntrinsicHeight)
    const lw = 130.0;
    return Builder(
      builder: (context) {
        return Column(
          children: [
            for (final (i, (l, v, cnt)) in rows.indexed)
              Tooltip(
                triggerMode: TooltipTriggerMode.tap,
                message: '$l\n${vnd(v)}${total > 0 ? ' · ${(v / total * 100).round()}%' : ''}${cnt > 0 ? ' · $cnt khoản' : ''}',
                child: Padding(
                  padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
                  child: Row(
                    children: [
                      SizedBox(
                        width: lw,
                        child: Text(l, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: n.tx)),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Container(
                          height: 10,
                          alignment: Alignment.centerLeft,
                          decoration: BoxDecoration(color: n.tx.withValues(alpha: .05), borderRadius: const BorderRadius.horizontal(right: Radius.circular(4))),
                          child: FractionallySizedBox(
                            widthFactor: math.max(1.5, v / max * 100) / 100,
                            child: Container(
                              decoration: BoxDecoration(color: color, borderRadius: const BorderRadius.horizontal(right: Radius.circular(4))),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 70,
                        child: Text(vndShort(v), textAlign: TextAlign.right, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: n.tx, fontFeatures: const [FontFeature.tabularFigures()])),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Biểu đồ cột theo tháng như barChart() của web: SVG khung 640×[height] co giãn theo bề rộng (chữ co theo),
/// lưới mờ, cột bo đầu 4; chạm / rê từng tháng để xem số.
class BarChart extends StatelessWidget {
  const BarChart({super.key, required this.labels, required this.series, this.height = 220, required this.tipLabel, this.empty});
  final List<String> labels;
  final List<(String, Color, List<num>)> series;
  final double height;
  final String Function(int) tipLabel;

  /// Chữ thay cho biểu đồ khi mọi cột đều 0 (null: vẫn vẽ trục).
  final String? empty;

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    if (empty != null && series.every((x) => x.$3.every((v) => v == 0))) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Text(empty!, style: TextStyle(color: n.mut)),
      );
    }
    final g = _BarPainter(labels, series, n.tx.withValues(alpha: .08), n.tx.withValues(alpha: .25), n.faint);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (series.length > 1)
          Transform.translate(
            offset: const Offset(0, -4),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Wrap(
                spacing: 16,
                children: [
                  for (final (name, c, _) in series)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(width: 10, height: 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
                        const SizedBox(width: 6),
                        Text(name, style: TextStyle(fontSize: 13, color: n.mut)),
                      ],
                    ),
                ],
              ),
            ),
          ),
        AspectRatio(
          aspectRatio: _BarPainter.vw / height,
          child: Builder(
            builder: (context) {
              const l = _BarPainter.l, r = _BarPainter.r, tp = _BarPainter.tp, bt = _BarPainter.bt;
              return Semantics(
                label: series.map((x) => x.$1).join(', '),
                child: Stack(
                  children: [
                    Positioned.fill(child: CustomPaint(painter: g)),
                    // vùng cột: lề trái l, phải r, trên tp, dưới bt trong khung 640×height (co theo bề rộng)
                    FractionallySizedBox(
                      widthFactor: (_BarPainter.vw - l - r) / _BarPainter.vw,
                      heightFactor: (height - tp - bt) / height,
                      alignment: const Alignment(2 * l / (l + r) - 1, 2 * tp / (tp + bt) - 1),
                      child: Row(
                        children: [
                          for (var i = 0; i < labels.length; i++)
                            Expanded(
                              child: Tooltip(
                                triggerMode: TooltipTriggerMode.tap,
                                message: [tipLabel(i), for (final (name, _, v) in series) '$name: ${vnd(i < v.length ? v[i] : 0)}'].join('\n'),
                                child: const _Hit(),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Ô bắt chuột của một tháng: rê vào thì nền mờ 5% (.chart .hit:hover).
class _Hit extends StatefulWidget {
  const _Hit();
  @override
  State<_Hit> createState() => _HitState();
}

class _HitState extends State<_Hit> {
  bool _h = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => _h = true),
    onExit: (_) => setState(() => _h = false),
    child: ColoredBox(color: _h ? context.neo.tx.withValues(alpha: .05) : Colors.transparent, child: const SizedBox.expand()),
  );
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.labels, this.series, this.grid, this.base, this.text);
  final List<String> labels;
  final List<(String, Color, List<num>)> series;
  final Color grid, base, text;
  static const vw = 640.0, l = 52.0, r = 8.0, tp = 10.0, bt = 24.0;

  /// Bước lưới "đẹp" (1, 2, 2.5, 5, 10 × 10^k) và đỉnh trục; chỉ số nguyên (không có 0,25 / 0,5).
  static (double, double) scale(num maxV) {
    final max = math.max(1.0, maxV.toDouble());
    final raw = max / 4;
    final p = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
    final step = [1, 2, 2.5, 5, 10].map((k) => k * p).firstWhere((v) => v >= raw && v == v.roundToDouble(), orElse: () => 10 * p);
    return (step, step * (max / step).ceil());
  }

  /// Chữ `text` của SVG: [at] là điểm chân chữ (baseline).
  void _text(Canvas c, String s, Offset at, TextAlign align) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(color: text, fontSize: 11, fontFamily: 'BeVietnamPro', fontFeatures: const [FontFeature.tabularFigures()]),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = align == TextAlign.right ? at.dx - tp.width : (align == TextAlign.center ? at.dx - tp.width / 2 : at.dx);
    tp.paint(c, Offset(dx, at.dy - tp.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    final k = size.width / vw;
    canvas.scale(k);
    final w = vw, h = size.height / k;
    final (step, top) = scale(series.expand((s) => s.$3).fold<num>(0, math.max));
    double y(num v) => tp + (h - tp - bt) * (1 - v / top);
    canvas.drawLine(Offset(l, y(0)), Offset(w - r, y(0)), Paint()..color = base..strokeWidth = 1);
    final line = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var v = 0.0; v <= top + 1e-9; v += step) {
      canvas.drawLine(Offset(l, y(v)), Offset(w - r, y(v)), line);
      _text(canvas, vndShort(v), Offset(l - 6, y(v) + 4), TextAlign.right);
    }
    final n = labels.length, ks = series.length;
    final band = (w - l - r) / n;
    const gap = 2.0;
    final bw = math.max(1.0, math.min(18.0, (band * .7 - gap * (ks - 1)) / ks));
    for (var i = 0; i < n; i++) {
      final x0 = l + band * i + (band - (bw * ks + gap * (ks - 1))) / 2;
      for (var j = 0; j < ks; j++) {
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
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BarPainter o) => o.series != series || o.grid != grid || o.text != text || o.base != base;
}
