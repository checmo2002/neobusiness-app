import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'cash.dart';
import 'common.dart';
import 'requests.dart' show fmtDay, thousands, vnDay, vnd;

/// Trạng thái hợp đồng: nhãn và kiểu màu (giống CTS của web).
const contractStatus = {'draft': ('Đang thảo', ''), 'signed': ('Đã ký', 'good'), 'active': ('Đang thực hiện', 'warn'), 'done': ('Hoàn tất', 'good'), 'cancelled': ('Đã huỷ', 'bad')};
const _liveStatus = ['signed', 'active', 'done'];

Color _stColor(Neo n, String st) => switch (contractStatus[st]?.$2) {
  'good' => n.good,
  'warn' => warnColor,
  'bad' => n.bad,
  _ => n.mut,
};

Widget contractChip(Neo n, String st) => StChip(contractStatus[st]?.$1 ?? st, _stColor(n, st));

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
    await showDialog<void>(
      context: context,
      builder: (_) => ContractDialog(s, id, onChanged: _load),
    );
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final head = BizHeader(
      Icons.work_outline,
      'Hợp đồng bán hàng',
      'Theo dõi hợp đồng, giá trị và tiền đã thu',
      action: FilledButton.icon(onPressed: () => _open(null), icon: const Icon(Icons.add, size: 18), label: const Text('Hợp đồng mới')),
    );
    final all = _all;
    if (all == null) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          head,
          _err != null
              ? Text(_err!, style: TextStyle(color: n.bad))
              : const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                ),
        ],
      );
    }
    final y = vnDay().substring(0, 4);
    final live = all.where((c) => _liveStatus.contains(c['status'])).toList();
    final signedY = live.where((c) => '${c['signedAt'] ?? ''}'.startsWith(y)).toList();
    num sum(Iterable<Map> l, num Function(Map) f) => l.fold<num>(0, (a, c) => a + f(c));
    final q = foldVi(_q).replaceAll(RegExp(r'[^a-z0-9]'), '');
    final list = all
        .where((c) => (_filter == 'all' || c['status'] == _filter) && (q.isEmpty || foldVi('${c['title']}${c['customer']}${c['code']}').replaceAll(RegExp(r'[^a-z0-9]'), '').contains(q)))
        .toList();
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 760;
        return RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              head,
              bizGrid([
                KpiTile('Ký trong năm $y', vndShort(sum(signedY, (c) => c['value'] as num)), sub: '${signedY.length} hợp đồng'),
                KpiTile('Đã thu', vndShort(sum(live, (c) => c['paid'] as num))),
                KpiTile('Còn phải thu', vndShort(sum(live, (c) => ((c['value'] as num) - (c['paid'] as num)).clamp(0, double.infinity)))),
                KpiTile('Đang thảo', '${all.where((c) => c['status'] == 'draft').length}', sub: 'chưa ký'),
              ], box.maxWidth >= 1000 ? 4 : 2),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final f in [('all', 'Tất cả'), for (final e in contractStatus.entries) (e.key, e.value.$1)])
                    ChoiceChip(label: Text(f.$2), selected: _filter == f.$1, showCheckmark: false, onSelected: (_) => setState(() => _filter = f.$1)),
                  SizedBox(
                    width: wide ? 260 : double.infinity,
                    child: TextField(
                      onChanged: (v) => setState(() => _q = v),
                      decoration: const InputDecoration(prefixIcon: Icon(Icons.search, size: 18), hintText: 'Tìm khách hàng, mã, tên', isDense: true),
                    ),
                  ),
                ],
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
                    if (wide) _headRow(n),
                    for (final c in list) wide ? _row(n, c) : _card(n, c),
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
      },
    );
  }

  static const _flex = [4, 2, 0, 2, 0]; // cột: hợp đồng, phụ trách, giá trị (120), đã thu, trạng thái (130)

  Widget _cells(List<Widget> cs) => Row(
    children: [
      for (var i = 0; i < cs.length; i++) ...[if (i > 0) const SizedBox(width: 12), _flex[i] == 0 ? SizedBox(width: i == 2 ? 120 : 130, child: cs[i]) : Expanded(flex: _flex[i], child: cs[i])],
    ],
  );

  Widget _headRow(Neo n) {
    Text h(String t, [TextAlign a = TextAlign.left]) => Text(
      t.toUpperCase(),
      textAlign: a,
      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .5, color: n.faint),
    );
    return Container(
      color: n.card2,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: _cells([h('Hợp đồng'), h('Phụ trách'), h('Giá trị', TextAlign.right), h('Đã thu'), h('Trạng thái')]),
    );
  }

  int _pct(Map c) => (c['value'] as num) > 0 ? ((c['paid'] as num) / (c['value'] as num) * 100).round().clamp(0, 100) : 0;

  Widget _bar(Neo n, int pct) => ClipRRect(
    borderRadius: BorderRadius.circular(3),
    child: LinearProgressIndicator(value: pct / 100, minHeight: 6, color: n.good, backgroundColor: n.card2),
  );

  Widget _titleBlock(Neo n, Map c) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        '${c['customer']}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      Text(
        '${c['code']} · ${c['title']}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: n.mut, fontSize: 12),
      ),
    ],
  );

  Widget _row(Neo n, Map c) {
    final u = s.userById(c['ownerId'] as int);
    final pct = _pct(c);
    return InkWell(
      onTap: () => _open(c['id'] as int),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: n.line.withValues(alpha: .6))),
        ),
        child: _cells([
          _titleBlock(n, c),
          Row(
            children: [
              Avatar(s, u, size: 22),
              const SizedBox(width: 6),
              Expanded(child: Text(u.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
            ],
          ),
          Text(
            vndShort(c['value'] as num),
            textAlign: TextAlign.right,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _bar(n, pct),
              const SizedBox(height: 3),
              Text('$pct% · ${vndShort(c['paid'] as num)}', style: TextStyle(fontSize: 12, color: n.mut)),
            ],
          ),
          Align(alignment: Alignment.centerLeft, child: contractChip(n, c['status'] as String)),
        ]),
      ),
    );
  }

  /// Điện thoại: mỗi hợp đồng một thẻ có nhãn thay cho bảng nhiều cột.
  Widget _card(Neo n, Map c) {
    final u = s.userById(c['ownerId'] as int);
    final pct = _pct(c);
    Widget lab(String l, Widget v) => Row(
      children: [
        SizedBox(
          width: 84,
          child: Text(l, style: TextStyle(color: n.faint, fontSize: 12)),
        ),
        Expanded(child: v),
      ],
    );
    return InkWell(
      onTap: () => _open(c['id'] as int),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: n.line.withValues(alpha: .6))),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: _titleBlock(n, c)),
                const SizedBox(width: 8),
                contractChip(n, c['status'] as String),
              ],
            ),
            const SizedBox(height: 8),
            lab('Giá trị', Text(vndShort(c['value'] as num), style: const TextStyle(fontWeight: FontWeight.w700))),
            const SizedBox(height: 4),
            lab(
              'Đã thu',
              Row(
                children: [
                  Expanded(child: _bar(n, pct)),
                  const SizedBox(width: 8),
                  Text('$pct% · ${vndShort(c['paid'] as num)}', style: TextStyle(fontSize: 12, color: n.mut)),
                ],
              ),
            ),
            const SizedBox(height: 4),
            lab(
              'Phụ trách',
              Row(
                children: [
                  Avatar(s, u, size: 20),
                  const SizedBox(width: 6),
                  Expanded(child: Text(u.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
                ],
              ),
            ),
          ],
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
    Widget pair(List<Widget> ws, bool narrow) => narrow
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < ws.length; i++) ...[if (i > 0) const SizedBox(height: 12), ws[i]],
            ],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < ws.length; i++) ...[if (i > 0) const SizedBox(width: 10), Expanded(child: ws[i])],
            ],
          );
    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: _loading && c == null
            ? const SizedBox(height: 200, child: Center(child: CircularProgressIndicator()))
            : LayoutBuilder(
                builder: (context, box) {
                  final narrow = box.maxWidth < 520;
                  return ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.all(20),
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.work_outline, size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(c != null ? '${c['code']}' : 'Hợp đồng mới', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                          ),
                          IconButton(tooltip: 'Đóng', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
                        ],
                      ),
                      const SizedBox(height: 14),
                      pair([
                        TextField(
                          controller: _customer,
                          inputFormatters: [LengthLimitingTextInputFormatter(160)],
                          decoration: const InputDecoration(labelText: 'Khách hàng'),
                        ),
                        TextField(
                          controller: _contact,
                          inputFormatters: [LengthLimitingTextInputFormatter(200)],
                          decoration: const InputDecoration(labelText: 'Liên hệ', hintText: 'Tên, SĐT, email'),
                        ),
                      ], narrow),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _title,
                        inputFormatters: [LengthLimitingTextInputFormatter(200)],
                        decoration: const InputDecoration(labelText: 'Nội dung hợp đồng', hintText: 'Ví dụ: Cung cấp phần mềm quản lý'),
                      ),
                      const SizedBox(height: 12),
                      pair([
                        TextField(
                          controller: _value,
                          keyboardType: TextInputType.number,
                          inputFormatters: [moneyFormatter],
                          decoration: const InputDecoration(labelText: 'Giá trị (₫)', hintText: '250.000.000'),
                        ),
                        DropdownButtonFormField<String>(
                          initialValue: _status,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Trạng thái'),
                          items: [for (final e in contractStatus.entries) DropdownMenuItem(value: e.key, child: Text(e.value.$1))],
                          onChanged: (v) => setState(() => _status = v!),
                        ),
                        DropdownButtonFormField<int>(
                          key: ValueKey('o${c?['id']}'),
                          initialValue: _owner,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Phụ trách'),
                          items: [
                            for (final u in owners)
                              DropdownMenuItem(
                                value: u.id,
                                child: Text(u.name, overflow: TextOverflow.ellipsis),
                              ),
                          ],
                          onChanged: (v) => setState(() => _owner = v),
                        ),
                      ], narrow),
                      const SizedBox(height: 12),
                      pair([
                        DayField('Ngày ký', _signedAt, (v) => setState(() => _signedAt = v), clearable: true),
                        DayField('Bắt đầu', _startDay, (v) => setState(() => _startDay = v), clearable: true),
                        DayField('Kết thúc', _endDay, (v) => setState(() => _endDay = v), clearable: true),
                      ], narrow),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _note,
                        minLines: 2,
                        maxLines: 5,
                        inputFormatters: [LengthLimitingTextInputFormatter(2000)],
                        decoration: const InputDecoration(labelText: 'Ghi chú'),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Đóng')),
                          const SizedBox(width: 8),
                          FilledButton(onPressed: _busy ? null : _save, child: Text(c != null ? 'Lưu' : 'Tạo hợp đồng')),
                        ],
                      ),
                      if (c != null) ...[
                        const SizedBox(height: 18),
                        Text('Tiền đã thu · ${vnd(c['paid'] as num)} / ${vnd(c['value'] as num)}', style: const TextStyle(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 8),
                        if (_pays.isEmpty) Text('Chưa thu đợt nào.', style: TextStyle(color: n.mut)),
                        for (final p in _pays)
                          Container(
                            key: ValueKey(p['id']),
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.only(left: 10),
                            decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(10)),
                            child: Row(
                              children: [
                                Icon(Icons.check, size: 14, color: n.good),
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
                                  ),
                                ),
                                trashButton(context, hint: 'Bấm lần nữa để xoá khoản thu', label: 'Xoá khoản thu', onConfirm: () => _delPay(p), size: 15),
                              ],
                            ),
                          ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.end,
                          children: [
                            SizedBox(
                              width: narrow ? double.infinity : 170,
                              child: TextField(
                                controller: _payAmount,
                                keyboardType: TextInputType.number,
                                inputFormatters: [moneyFormatter],
                                decoration: const InputDecoration(labelText: 'Số tiền thu', hintText: '100.000.000'),
                              ),
                            ),
                            SizedBox(width: narrow ? double.infinity : 160, child: DayField('Ngày', _payDay, (v) => setState(() => _payDay = v ?? _payDay))),
                            SizedBox(
                              width: narrow ? double.infinity : 170,
                              child: TextField(
                                controller: _payNote,
                                inputFormatters: [LengthLimitingTextInputFormatter(200)],
                                decoration: const InputDecoration(labelText: 'Ghi chú', hintText: 'Đợt 1'),
                              ),
                            ),
                            OutlinedButton(onPressed: _busy ? null : _pay, child: const Text('Ghi thu')),
                          ],
                        ),
                      ],
                    ],
                  );
                },
              ),
      ),
    );
  }
}
