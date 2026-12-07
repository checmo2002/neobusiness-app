import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'cash.dart';
import 'common.dart';
import 'daily_kit.dart';
import 'icons.dart';
import 'jobs.dart' show HrChip, hrSeg;
import 'requests.dart' show fmtDay, thousands, vnDay, vnd;

/// Trạng thái hợp đồng: nhãn và kiểu màu (giống CTS của web).
const contractStatus = {'draft': ('Đang thảo', ''), 'signed': ('Đã ký', 'good'), 'active': ('Đang thực hiện', 'warn'), 'done': ('Hoàn tất', 'good'), 'cancelled': ('Đã huỷ', 'bad')};
const _liveStatus = ['signed', 'active', 'done'];

/// .chip theo CTS của web.
Widget contractChip(Neo n, String st) => HrChip(contractStatus[st]?.$1 ?? st, tone: contractStatus[st]?.$2 ?? '');

/// Mục "Hợp đồng": ai có `me.canContracts` (quản trị viên, Ban lãnh đạo, phòng ban bật Hợp đồng).
class ContractsPage extends StatefulWidget {
  const ContractsPage(this.store, {super.key});
  final Store store;
  @override
  State<ContractsPage> createState() => _ContractsPageState();
}

class _ContractsPageState extends State<ContractsPage> {
  Store get s => widget.store;
  List<Map>? _all;
  String? _err;
  String _filter = 'all', _q = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      _all = ((await s.api.get('/api/contracts') as Map)['contracts'] as List).cast<Map>();
      _err = null;
    } on ApiError catch (e) {
      _err = e.message;
    }
    if (mounted) setState(() {});
  }

  Future<void> _open(int? id) async {
    await showWebModal<void>(context, builder: (_) => ContractDialog(s, id, onChanged: _load));
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final head = BizHeader('briefcase', 'Hợp đồng bán hàng', 'Theo dõi hợp đồng, giá trị và tiền đã thu', store: s, action: Btn('Hợp đồng mới', kind: BtnKind.primary, icon: 'plus', small: isPhone(context), height: isPhone(context) ? 36 : null, onTap: () => _open(null))); // .top .btn trên điện thoại: cao 36, chữ 13
    final all = _all;
    final phone = isPhone(context);
    Widget body;
    if (all == null) {
      body = _err != null ? webEmpty(context, _err!) : webEmpty(context, 'Đang tải…');
    } else {
      final y = vnDay().substring(0, 4);
      final live = all.where((c) => _liveStatus.contains(c['status'])).toList();
      final signedY = live.where((c) => '${c['signedAt'] ?? ''}'.startsWith(y)).toList();
      num sum(Iterable<Map> l, num Function(Map) f) => l.fold<num>(0, (a, c) => a + f(c));
      final q = foldVi(_q).replaceAll(RegExp(r'[^a-z0-9]'), '');
      final list = all
          .where((c) => (_filter == 'all' || c['status'] == _filter) && (q.isEmpty || foldVi('${c['title']}${c['customer']}${c['code']}').replaceAll(RegExp(r'[^a-z0-9]'), '').contains(q)))
          .toList();
      final seg = hrSeg(context, [('all', 'Tất cả'), for (final e in contractStatus.entries) (e.key, e.value.$1)], _filter, (v) => setState(() => _filter = v));
      final search = WSearch(hint: 'Tìm khách hàng, mã, tên', width: phone ? null : 260, onChanged: (v) => setState(() => _q = v));
      body = RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: attBodyPad(context),
          children: [
            bizGrid([
              KpiTile('Ký trong năm $y', vndShort(sum(signedY, (c) => c['value'] as num)), sub: '${signedY.length} hợp đồng'),
              KpiTile('Đã thu', vndShort(sum(live, (c) => c['paid'] as num)), sub: ''),
              KpiTile('Còn phải thu', vndShort(sum(live, (c) => ((c['value'] as num) - (c['paid'] as num)).clamp(0, double.infinity))), sub: ''),
              KpiTile('Đang thảo', '${all.where((c) => c['status'] == 'draft').length}', sub: 'chưa ký'),
            ], kpiCols(context)),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, c) => c.maxWidth >= 900
                  ? Row(children: [seg, const Spacer(), search])
                  : Wrap(spacing: 8, runSpacing: 8, children: [seg, SizedBox(width: phone ? c.maxWidth : 260, child: search)]),
            ),
            const SizedBox(height: 10),
            Container(
              decoration: BoxDecoration(
                color: n.card,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: n.line),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _headRow(n, phone),
                  for (final c in list) _ContractRow(s, c, phone, () => _open(c['id'] as int)),
                  if (list.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text('Chưa có hợp đồng nào.', style: TextStyle(color: n.mut)),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [head, Expanded(child: body)],
    );
  }

  Widget _headRow(Neo n, bool phone) {
    Text h(String t, [TextAlign a = TextAlign.left]) => Text(
      t.toUpperCase(),
      textAlign: a,
      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .55, color: n.faint),
    );
    return Container(
      color: n.card2,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: phone
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [Expanded(child: h('Hợp đồng')), h('Giá trị', TextAlign.right)]),
                const SizedBox(height: 12),
                h('Trạng thái'),
              ],
            )
          : ctCells([h('Hợp đồng'), h('Phụ trách'), h('Giá trị', TextAlign.right), h('Đã thu', TextAlign.right), h('Trạng thái')]),
    );
  }
}

/// Lưới cột .ct-row: 2fr 1fr 120px minmax(120px,1fr) 130px, cách 12; hai cột số canh phải, Giá trị – Đã thu cách 32, Đã thu – Trạng thái cách 24 cho khỏi dính.
Widget ctCells(List<Widget> cs) => LayoutBuilder(
  builder: (context, c) {
    final free = c.maxWidth - 120 - 130 - 80;
    final fr = free / 4; // 2fr + 1fr + 1fr
    final pay = fr < 120 ? 120.0 : fr;
    final rest = free - pay;
    return Row(
      children: [
        SizedBox(width: rest * 2 / 3, child: cs[0]),
        const SizedBox(width: 12),
        SizedBox(width: rest / 3, child: cs[1]),
        const SizedBox(width: 12),
        SizedBox(width: 120, child: cs[2]),
        const SizedBox(width: 32),
        SizedBox(width: pay, child: cs[3]),
        const SizedBox(width: 24),
        SizedBox(width: 130, child: cs[4]),
      ],
    );
  },
);

/// Một dòng .ct-row (rê chuột nền đỏ nhạt 6%); điện thoại: hợp đồng + giá trị, trạng thái xuống dòng.
class _ContractRow extends StatefulWidget {
  const _ContractRow(this.s, this.c, this.phone, this.onTap);
  final Store s;
  final Map c;
  final bool phone;
  final VoidCallback onTap;
  @override
  State<_ContractRow> createState() => _ContractRowState();
}

class _ContractRowState extends State<_ContractRow> {
  bool _h = false;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final c = widget.c;
    final u = widget.s.userById(c['ownerId'] as int);
    final pct = (c['value'] as num) > 0 ? ((c['paid'] as num) / (c['value'] as num) * 100).round().clamp(0, 100) : 0;
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${c['customer']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, color: n.tx, fontSize: 15)),
        Text('${c['code']} · ${c['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: n.mut, fontSize: 12)),
      ],
    );
    final value = Text(vndShort(c['value'] as num), textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.w700, color: n.tx, fontFeatures: const [FontFeature.tabularFigures()]));
    final chip = Align(alignment: Alignment.centerLeft, child: FittedBox(fit: BoxFit.scaleDown, child: contractChip(n, c['status'] as String)));
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _h = true),
      onExit: (_) => setState(() => _h = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: _h ? n.acc.withValues(alpha: .06) : null,
            border: Border(bottom: BorderSide(color: n.line.withValues(alpha: .6))),
          ),
          child: widget.phone
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [Expanded(child: title), const SizedBox(width: 12), value]),
                    const SizedBox(height: 12),
                    chip,
                  ],
                )
              : ctCells([
                  title,
                  Row(
                    children: [
                      Avatar(widget.s, u, size: 22),
                      const SizedBox(width: 6),
                      Expanded(child: Text(u.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: n.mut))),
                    ],
                  ),
                  value,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        height: 5,
                        decoration: BoxDecoration(color: n.tx.withValues(alpha: .10), borderRadius: BorderRadius.circular(3)),
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: pct / 100,
                          child: Container(decoration: BoxDecoration(color: n.acc, borderRadius: BorderRadius.circular(3))),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$pct% · ${vndShort(c['paid'] as num)}',
                        textAlign: TextAlign.right,
                        style: TextStyle(fontSize: 11, color: n.mut, fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                    ],
                  ),
                  chip,
                ]),
        ),
      ),
    );
  }
}

/// Hộp sửa / tạo hợp đồng + các đợt đã thu (giống openContract của web).
class ContractDialog extends StatefulWidget {
  const ContractDialog(this.s, this.id, {super.key, required this.onChanged});
  final Store s;
  final int? id;
  final Future<void> Function() onChanged;
  @override
  State<ContractDialog> createState() => _ContractDialogState();
}

class _ContractDialogState extends State<ContractDialog> {
  Store get s => widget.s;
  int? _id;
  Map? _c;
  List<Map> _pays = [];
  bool _loading = false, _busy = false;
  final _customer = TextEditingController(), _contact = TextEditingController(), _title = TextEditingController(), _value = TextEditingController(), _note = TextEditingController();
  final _payAmount = TextEditingController(), _payNote = TextEditingController();
  String _status = 'draft';
  int? _owner;
  String? _signedAt, _startDay, _endDay;
  String _payDay = vnDay();

  @override
  void initState() {
    super.initState();
    _id = widget.id;
    _owner = s.myId;
    if (_id != null) _load();
  }

  @override
  void dispose() {
    for (final c in [_customer, _contact, _title, _value, _note, _payAmount, _payNote]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final r = await s.api.get('/api/contracts/$_id') as Map;
      final c = r['contract'] as Map;
      _c = c;
      _pays = (r['payments'] as List).cast<Map>();
      _customer.text = '${c['customer']}';
      _contact.text = '${c['contact'] ?? ''}';
      _title.text = '${c['title']}';
      _value.text = thousands(c['value'] as num);
      _note.text = '${c['note'] ?? ''}';
      _status = c['status'] as String;
      _owner = c['ownerId'] as int;
      _signedAt = c['signedAt'] as String?;
      _startDay = c['startDay'] as String?;
      _endDay = c['endDay'] as String?;
    } on ApiError catch (e) {
      if (mounted) {
        bizToast(context, e.message);
        Navigator.pop(context);
      }
      return;
    }
    if (mounted) setState(() => _loading = false);
  }

  List<User> get _owners {
    final me = s.me;
    final lead = me['isAdmin'] == true || s.departments.any((d) => d['id'] == me['deptId'] && d['kind'] == 'leadership');
    final heads = ['truong_phong', 'pho_phong', 'truong_nhom'].contains(me['position']);
    return s.users.values.where((u) => !u.bot && (u.id == s.myId || lead || (heads && u.deptId == me['deptId']) || (_c != null && u.id == _c!['ownerId']))).toList();
  }

  Future<void> _run(Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
    } on ApiError catch (e) {
      if (mounted) bizToast(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_customer.text.trim().isEmpty || _title.text.trim().isEmpty || _value.text.isEmpty) return bizToast(context, 'Nhập khách hàng, nội dung và giá trị hợp đồng');
    await _run(() async {
      final body = {
        'customer': _customer.text,
        'contact': _contact.text,
        'title': _title.text,
        'value': _value.text,
        'status': _status,
        'ownerId': _owner,
        'signedAt': _signedAt ?? '',
        'startDay': _startDay ?? '',
        'endDay': _endDay ?? '',
        'note': _note.text,
      };
      final r = await s.api.post(_id == null ? '/api/contracts' : '/api/contracts/$_id', body) as Map;
      final c = r['contract'] as Map;
      if (mounted) bizToast(context, _id == null ? 'Đã tạo ${c['code']}' : 'Đã lưu hợp đồng');
      _id = c['id'] as int;
      await widget.onChanged();
      await _load();
    });
  }

  Future<void> _pay() async {
    if (_payAmount.text.isEmpty) return bizToast(context, 'Nhập số tiền đã thu');
    await _run(() async {
      await s.api.post('/api/contracts/$_id/payments', {'amount': _payAmount.text, 'day': _payDay, 'note': _payNote.text});
      if (mounted) bizToast(context, 'Đã ghi khoản thu');
      _payAmount.clear();
      _payNote.clear();
      await widget.onChanged();
      await _load();
    });
  }

  Future<void> _delPay(Map p) => _run(() async {
    await s.api.post('/api/contracts/payments/${p['id']}/delete');
    await widget.onChanged();
    await _load();
  });

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final c = _c;
    final owners = _owners;
    if (!owners.any((u) => u.id == _owner)) owners.add(s.userById(_owner!));
    // .row của web: các ô flex, hẹp quá tổng min-width thì xuống dòng
    Widget row(List<(Widget, int, double)> ws, {double gap = 10}) => LayoutBuilder(
      builder: (context, box) => box.maxWidth >= ws.fold<double>(0, (a, w) => a + w.$3) + gap * (ws.length - 1)
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < ws.length; i++) ...[if (i > 0) SizedBox(width: gap), ws[i].$2 == 0 ? SizedBox(width: ws[i].$3, child: ws[i].$1) : Expanded(flex: ws[i].$2, child: ws[i].$1)],
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < ws.length; i++) ...[if (i > 0) const SizedBox(height: 12), ws[i].$1],
              ],
            ),
    );
    if (_loading && c == null) {
      return ModalBody(title: 'Hợp đồng', icon: 'briefcase', children: [webEmpty(context, 'Đang tải…')]);
    }
    return ModalBody(
      title: c != null ? '${c['code']}' : 'Hợp đồng mới',
      icon: 'briefcase',
      children: [
        const SizedBox(height: 14),
        row([(flField(context, 'Khách hàng', _customer, max: 160), 2, 220), (flField(context, 'Liên hệ', _contact, hint: 'Tên, SĐT, email', max: 200), 1, 180)]),
        const SizedBox(height: 12),
        flField(context, 'Nội dung hợp đồng', _title, hint: 'Ví dụ: Cung cấp phần mềm quản lý', max: 200),
        const SizedBox(height: 12),
        row([
          (flField(context, 'Giá trị (₫)', _value, hint: '250.000.000', kb: TextInputType.number, fmt: [moneyFormatter]), 1, 180),
          (Fl('Trạng thái', FlSelect<String>(_status, [for (final e in contractStatus.entries) (e.key, e.value.$1)], (v) => setState(() => _status = v!))), 1, 160),
          (Fl('Phụ trách', FlSelect<int>(_owner!, [for (final u in owners) (u.id, u.name)], (v) => setState(() => _owner = v), key: ValueKey('o${c?['id']}'))), 1, 180),
        ]),
        const SizedBox(height: 12),
        row([
          (DayField('Ngày ký', _signedAt, (v) => setState(() => _signedAt = v), clearable: true), 1, 0),
          (DayField('Bắt đầu', _startDay, (v) => setState(() => _startDay = v), clearable: true), 1, 0),
          (DayField('Kết thúc', _endDay, (v) => setState(() => _endDay = v), clearable: true), 1, 0),
        ]),
        const SizedBox(height: 12),
        flField(context, 'Ghi chú', _note, lines: 2, max: 2000),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Btn('Đóng', onTap: () => Navigator.pop(context)),
            const SizedBox(width: 12),
            Btn(c != null ? 'Lưu' : 'Tạo hợp đồng', kind: BtnKind.primary, onTap: _busy ? null : _save),
          ],
        ),
        if (c != null) ...[
          const SizedBox(height: 12),
          Text(
            'TIỀN ĐÃ THU · ${vnd(c['paid'] as num)} / ${vnd(c['value'] as num)}'.toUpperCase(),
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .66, color: n.faint),
          ),
          const SizedBox(height: 6),
          if (_pays.isEmpty) Text('Chưa thu đợt nào.', style: TextStyle(color: n.mut)),
          for (final p in _pays)
            Container(
              key: ValueKey(p['id']),
              margin: const EdgeInsets.only(bottom: 4),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              constraints: const BoxConstraints(minHeight: 36),
              decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(10)),
              child: Row(
                children: [
                  NeoIcon('check', size: 14, color: n.good),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: vnd(p['amount'] as num),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          TextSpan(text: ' · ${fmtDay(p['day'] as String)}${'${p['note'] ?? ''}'.isNotEmpty ? ' · ${p['note']}' : ''}'),
                        ],
                      ),
                      style: TextStyle(fontSize: 13, color: n.tx),
                    ),
                  ),
                  trashButton(context, hint: 'Bấm lần nữa để xoá khoản thu', label: 'Xoá khoản thu', onConfirm: () => _delPay(p), size: 13, box: 24),
                ],
              ),
            ),
          const SizedBox(height: 10),
          row(gap: 8, [
            (flField(context, 'Số tiền thu', _payAmount, hint: '100.000.000', kb: TextInputType.number, fmt: [moneyFormatter]), 1, 140),
            (DayField('Ngày', _payDay, (v) => setState(() => _payDay = v ?? _payDay)), 0, 160),
            (flField(context, 'Ghi chú', _payNote, hint: 'Đợt 1', max: 200), 1, 140),
            (Btn('Ghi thu', onTap: _busy ? null : _pay), 0, 90),
          ]),
        ],
      ],
    );
  }
}
