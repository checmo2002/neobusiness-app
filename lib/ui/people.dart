import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart';
import 'jobs.dart';
import 'requests.dart' show vnd, vnDay, fmtDay, fnum, shiftMonth, monthName;

const _leadPos = ['chu_tich', 'pho_chu_tich', 'tong_giam_doc', 'pho_tong_giam_doc', 'thanh_vien_bld'];
const _deptPos = ['truong_phong', 'pho_phong', 'truong_nhom', 'nhan_vien'];

/// Mục Nhân sự (chỉ Nhân sự và quản trị viên): chờ duyệt, link mời, tuyển dụng, hồ sơ, ca làm, lương.
class PeoplePage extends StatefulWidget {
  const PeoplePage(this.store, {super.key});
  final Store store;
  @override
  State<PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends State<PeoplePage> {
  Store get s => widget.store;
  String _tab = 'join';
  Map<String, dynamic>? _d; // dữ liệu của thẻ đang mở
  String? _err;
  String _pq = '';
  String _month = vnDay().substring(0, 7);
  final Set<int> _sel = {};
  String _shTo = '';
  late String _feat = _featKey;
  StreamSubscription? _sub;

  bool _on(String k) => k == 'jobs' ? s.features['jobs'] == true : s.features[k] != false;
  String get _featKey => '${_on('jobs')}${_on('attendance')}${_on('money')}';
  int get _pending => (s.boot['hrPending'] ?? 0) as int;

  List<(String, String, IconData)> get _tabs => [
    ('join', 'Chờ duyệt', Icons.check),
    ('invite', 'Link mời', Icons.link),
    if (_on('jobs')) ('jobs', 'Tuyển dụng', Icons.work_outline),
    ('profiles', 'Hồ sơ', Icons.person_outline),
    if (_on('attendance')) ('shifts', 'Ca làm', Icons.schedule),
    if (_on('money')) ('payroll', 'Lương', Icons.payments_outlined),
  ];

  @override
  void initState() {
    super.initState();
    s.addListener(_onStore);
    _sub = s.events.listen((m) {
      if (m['type'] == 'join-requests') {
        s.boot['hrPending'] = m['count'];
        _tab == 'join' ? _load() : setState(() {});
      }
    });
    _load();
  }

  @override
  void dispose() {
    s.removeListener(_onStore);
    _sub?.cancel();
    _invLabel.dispose();
    super.dispose();
  }

  void _onStore() {
    if (_featKey == _feat) return;
    _feat = _featKey; // công tắc nền tảng đổi (sự kiện "refresh")
    _load();
  }

  Future<void> _load() async {
    if (!_tabs.any((t) => t.$1 == _tab)) _tab = 'join';
    final tab = _tab;
    if (tab == 'jobs') return setState(() {});
    try {
      final d = (await s.api.get(switch (tab) {
        'join' => '/api/hr/joins',
        'invite' => '/api/hr/invites',
        'profiles' => '/api/hr/profiles',
        'shifts' => '/api/hr/shifts',
        _ => '/api/hr/payroll?month=$_month',
      }) as Map).cast<String, dynamic>();
      if (tab != _tab) return;
      _d = d;
      _err = null;
      if (tab == 'join') s.boot['hrPending'] = (d['pending'] as List).length;
    } on ApiError catch (e) {
      if (tab == _tab) _err = e.message;
    }
    if (mounted) setState(() {});
  }

  void _go(String t) {
    setState(() {
      _tab = t;
      _d = null;
      _err = null;
    });
    _load();
  }

  Future<void> _call(Future<dynamic> f, String ok) async {
    try {
      await f;
      if (mounted) hrToast(context, ok);
      _load();
    } on ApiError catch (e) {
      if (mounted) hrToast(context, e.message, 6000);
    }
  }

  Future<void> _form(String title, List<HrField> fields, Future<dynamic> Function(Map<String, String>) submit, String ok, {String okBtn = 'Lưu', String? note}) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (_) => HrFormDialog(title: title, fields: fields, submit: submit, ok: okBtn, note: note),
    );
    if (r == true && mounted) {
      hrToast(context, ok);
      _load();
    }
  }

  String _dept(Object? id) => s.departments.where((d) => d['id'] == id).firstOrNull?['name'] as String? ?? '';
  Map<String, String> _deptOpts({bool lead = true}) => {for (final d in s.departments.where((d) => lead || d['kind'] != 'leadership')) '${d['id']}': '${d['name']}'};

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 760;
        final pad = wide ? 24.0 : 14.0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            HrHeader(Icons.groups_outlined, 'Nhân sự', 'Mời và duyệt người mới, tuyển dụng, hồ sơ${_on('attendance') ? ', ca làm' : ''}${_on('money') ? ', lương' : ''}', pad: pad),
            HrTabs(_tabs, _tab, _go, pad: pad, badges: {'join': _pending}),
            Expanded(
              child: _tab == 'jobs'
                  ? HrJobs(s, pad: pad)
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        padding: EdgeInsets.fromLTRB(pad, 18, pad, 40),
                        children: [
                          if (_err != null) Text(_err!, style: TextStyle(color: n.bad)),
                          if (_d == null && _err == null) Text('Đang tải…', style: TextStyle(color: n.mut)),
                          if (_d != null)
                            ...switch (_tab) {
                              'join' => _join(_d!),
                              'invite' => _invite(_d!),
                              'profiles' => _profiles(_d!),
                              'shifts' => _shifts(_d!),
                              _ => _payroll(_d!),
                            },
                        ],
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }

  // ------------------------------------------------ Chờ duyệt
  HrRow Function(bool) _joinRow(Map r, List<Widget> actions) => (first) {
    final u = (r['user'] as Map).cast<String, dynamic>();
    return HrRow(
      divider: !first,
      leading: Avatar(s, User(u), size: 40),
      title: '${u['name']}',
      sub: '${u['email']} · ${r['source'] == 'job' ? 'ứng tuyển' : 'qua link mời'} · ${hrWhen(r['createdAt'] as int)}',
      note: '${r['note'] ?? ''}'.isEmpty ? null : '“${r['note']}”',
      actions: actions,
    );
  };

  List<Widget> _join(Map d) {
    final n = context.neo;
    final pending = (d['pending'] as List).cast<Map>();
    final recent = (d['recent'] as List).cast<Map>();
    return [
      hrPanel(
        context,
        title: 'Chờ duyệt · ${pending.length}',
        children: [
          if (pending.isEmpty) Text('Chưa có ai xin vào. Gửi link mời ở tab Link mời.', style: TextStyle(color: n.mut)),
          ...hrRows([
            for (final r in pending)
              _joinRow(r, [
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: n.good, minimumSize: const Size(0, 36)),
                  onPressed: () => _approve(r),
                  icon: const Icon(Icons.check, size: 16),
                  label: const Text('Nhận vào…'),
                ),
                OutlinedButton(onPressed: () => _reject(r), child: const Text('Từ chối')),
              ]),
          ]),
          const SizedBox(height: 12),
          Text(
            'Kiểm tra đúng người (tên, email, lời nhắn) trước khi nhận. Người được nhận thấy kênh chung, kênh của phòng được xếp và làm việc như nhân viên.',
            style: TextStyle(color: n.mut, fontSize: 13),
          ),
        ],
      ),
      if (recent.isNotEmpty)
        hrPanel(
          context,
          title: 'Đã xử lý gần đây',
          children: [
            ...hrRows([
              for (final r in recent) _joinRow(r, [r['status'] == 'approved' ? const HrChip('Đã nhận', tone: 'good') : const HrChip('Đã từ chối', tone: 'bad')]),
            ]),
          ],
        ),
    ];
  }

  void _approve(Map r) {
    final name = (r['user'] as Map)['name'];
    final first = s.departments.any((x) => x['id'] == r['deptId'])
        ? r['deptId']
        : (s.departments.where((x) => x['kind'] != 'leadership').firstOrNull ?? s.departments.firstOrNull)?['id']; // phòng ban ghi trên link mời
    _form(
      'Nhận $name vào công ty',
      [
        HrField('deptId', 'Phòng ban', kind: 'select', value: '$first', options: _deptOpts()),
        HrField(
          'position',
          'Chức vụ',
          kind: 'select',
          optionsOf: (v) {
            final lead = s.departments.any((x) => '${x['id']}' == v['deptId'] && x['kind'] == 'leadership');
            return {for (final k in lead ? _leadPos : _deptPos) k: positions[k]!};
          },
        ),
      ],
      (v) => s.api.post('/api/hr/joins/${r['id']}/approve', {'deptId': int.parse(v['deptId']!), 'position': v['position']}),
      'Đã nhận $name',
      okBtn: 'Nhận vào công ty',
    );
  }

  void _reject(Map r) => _form(
    'Từ chối yêu cầu',
    [const HrField('note', 'Lý do (người xin vào sẽ thấy, không bắt buộc)', max: 200)],
    (v) => s.api.post('/api/hr/joins/${r['id']}/reject', v),
    'Đã từ chối',
    okBtn: 'Từ chối',
  );

  // ------------------------------------------------ Link mời
  final _invLabel = TextEditingController();
  String _invDept = '', _invDays = '7';

  List<Widget> _invite(Map d) {
    final n = context.neo;
    final act = (d['invites'] as List).cast<Map>().where((i) => i['active'] == true).toList();
    return [
      hrPanel(
        context,
        title: 'Tạo link mời',
        children: [
          Text('Gửi link (Zalo, email…) hoặc cho quét mã QR. Người nhận tạo tài khoản cá nhân rồi bấm xin vào; bạn duyệt ở tab Chờ duyệt.', style: TextStyle(color: n.mut)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 220, maxWidth: 420),
                child: TextField(
                  controller: _invLabel,
                  maxLength: 80,
                  decoration: const InputDecoration(labelText: 'Ghi chú (để bạn nhớ link này gửi cho ai)', hintText: 'Ví dụ: Tuyển đợt tháng 12', counterText: ''),
                ),
              ),
              SizedBox(
                width: 200,
                child: DropdownButtonFormField<String>(
                  initialValue: _invDept,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Gợi ý phòng ban'),
                  items: [
                    const DropdownMenuItem(value: '', child: Text('Không')),
                    for (final e in _deptOpts(lead: false).entries)
                      DropdownMenuItem(
                        value: e.key,
                        child: Text(e.value, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => _invDept = v ?? '',
                ),
              ),
              SizedBox(
                width: 170,
                child: DropdownButtonFormField<String>(
                  initialValue: _invDays,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Hết hạn sau'),
                  items: const [
                    DropdownMenuItem(value: '7', child: Text('7 ngày')),
                    DropdownMenuItem(value: '30', child: Text('30 ngày')),
                    DropdownMenuItem(value: '0', child: Text('Không hết hạn')),
                  ],
                  onChanged: (v) => _invDays = v ?? '7',
                ),
              ),
              FilledButton.icon(
                onPressed: () => _call(
                  s.api.post('/api/hr/invites', {'label': _invLabel.text, 'deptId': _invDept.isEmpty ? null : int.parse(_invDept), 'days': int.parse(_invDays)}).then((_) => _invLabel.clear()),
                  'Đã tạo link mời',
                ),
                icon: const Icon(Icons.link, size: 18),
                label: const Text('Tạo link'),
              ),
            ],
          ),
        ],
      ),
      if (act.isEmpty) Text('Chưa có link mời nào đang dùng.', style: TextStyle(color: n.mut)),
      LayoutBuilder(
        builder: (context, c) {
          final cols = (c.maxWidth / 360).floor().clamp(1, 4);
          final w = (c.maxWidth - 16 * (cols - 1)) / cols;
          return Wrap(
            spacing: 16,
            children: [for (final i in act) SizedBox(width: w, child: _inviteCard(i))],
          );
        },
      ),
    ];
  }

  // shortcut: chưa vẽ mã QR (app chưa có gói tạo QR, giống màn hình QR chấm công); thêm gói `qr` thì vẽ mã cho đường dẫn này.
  Widget _inviteCard(Map i) {
    final n = context.neo;
    final url = '${s.api.baseUrl}/join/${i['code']}';
    final meta = [if (i['deptId'] != null) 'Phòng ${_dept(i['deptId'])}', i['expiresAt'] != null ? 'hết hạn ${hrDate(i['expiresAt'] as int)}' : 'không hết hạn', '${i['uses']} lượt mở'].join(' · ');
    return hrPanel(
      context,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: n.acc.withValues(alpha: .14), borderRadius: BorderRadius.circular(12)),
              child: Icon(Icons.link, color: n.acc),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${i['label']}'.isEmpty ? 'Link mời' : '${i['label']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(meta, style: TextStyle(color: n.mut, fontSize: 12.5)),
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(8)),
                    child: SelectableText(url, style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5)),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: url));
                          if (mounted) hrToast(context, 'Đã chép link');
                        },
                        icon: const Icon(Icons.copy, size: 16),
                        label: const Text('Chép link'),
                      ),
                      OutlinedButton(onPressed: () => _call(s.api.post('/api/hr/invites/${i['id']}/disable'), 'Đã tắt link'), child: const Text('Tắt link')),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ------------------------------------------------ Hồ sơ
  String _remind(Map r) {
    final k = r['inDays'] as int, day = r['day'] as String;
    if (r['kind'] == 'birthday') {
      return 'Sinh nhật ${k == 0
          ? 'hôm nay 🎂'
          : k == 1
          ? 'ngày mai'
          : 'sau $k ngày (${fmtDay(day)})'}';
    }
    return 'Hợp đồng ${r['type'] ?? ''} hết hạn ${k == 0 ? 'hôm nay' : 'sau $k ngày (${fmtDay(day)})'}';
  }

  List<Widget> _profiles(Map d) {
    final n = context.neo;
    final ct = (d['contractTypes'] as Map).cast<String, String>();
    final all = (d['profiles'] as List).cast<Map>();
    final q = foldVi(_pq);
    final rows = all.where((p) => q.isEmpty || foldVi('${p['name']} ${p['email']} ${p['phone']}').contains(q)).toList();
    final reminders = (d['reminders'] as List).cast<Map>();
    final today = vnDay();
    Widget faint(String v) => v.isEmpty ? Text('—', style: TextStyle(color: n.faint)) : Text(v);
    return [
      if (reminders.isNotEmpty)
        hrPanel(
          context,
          title: 'Sắp tới',
          icon: Icons.notifications_none,
          children: [
            ...hrRows([
              for (final r in reminders)
                (first) => HrRow(
                  divider: !first,
                  leading: Avatar(s, s.userById(r['userId'] as int), size: 34),
                  title: '${r['name']}',
                  sub: _remind(r),
                  actions: [if (r['kind'] == 'contract') const HrChip('Gia hạn?', tone: 'warn')],
                ),
            ]),
          ],
        ),
      hrPanel(
        context,
        title: 'Hồ sơ nhân viên · ${all.length}',
        trailing: Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 260,
              child: TextField(
                decoration: const InputDecoration(hintText: 'Tìm tên, email, số điện thoại', prefixIcon: Icon(Icons.search), isDense: true),
                onChanged: (v) => setState(() => _pq = v),
              ),
            ),
            OutlinedButton.icon(onPressed: () => _csv('profiles'), icon: const Icon(Icons.download, size: 16), label: const Text('Xuất CSV')),
          ],
        ),
        children: [
          _RTable(
            const [('Nhân viên', 3), ('Phòng ban', 2), ('Ngày vào làm', 2), ('Sinh nhật', 2), ('Hợp đồng', 2), ('Hết hạn', 2), ('SĐT', 2), ('', 0)],
            [
              for (final p in rows)
                [
                  Row(
                    children: [
                      Avatar(s, s.userById(p['userId'] as int), size: 30),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${p['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text(
                              '${p['email']}',
                              style: TextStyle(color: n.faint, fontSize: 12),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  Text(_dept(p['deptId'])),
                  Text(dmy('${p['startDate']}'.isNotEmpty ? '${p['startDate']}' : '${p['joined']}')),
                  faint(dmy('${p['birthday']}')),
                  Text(ct[p['contractType']] ?? '—'),
                  '${p['contractEnd']}'.isEmpty ? faint('') : ('${p['contractEnd']}'.compareTo(today) < 0 ? HrChip(dmy('${p['contractEnd']}'), tone: 'bad') : Text(dmy('${p['contractEnd']}'))),
                  Text('${p['phone']}'.isEmpty ? '—' : '${p['phone']}'),
                  OutlinedButton.icon(onPressed: () => _editProfile(p, ct), icon: const Icon(Icons.edit_outlined, size: 16), label: const Text('Sửa')),
                ],
            ],
          ),
        ],
      ),
    ];
  }

  void _editProfile(Map p, Map<String, String> ct) => _form(
    'Hồ sơ ${p['name']}',
    [
      HrField('birthday', 'Ngày sinh', kind: 'date', value: '${p['birthday']}', half: true),
      HrField('phone', 'Số điện thoại', value: '${p['phone']}', max: 30, half: true),
      HrField('startDate', 'Ngày vào làm', kind: 'date', value: '${p['startDate']}'.isNotEmpty ? '${p['startDate']}' : '${p['joined']}', half: true),
      HrField('contractType', 'Loại hợp đồng', kind: 'select', value: '${p['contractType']}', options: {'': 'Chưa ghi', ...ct}, half: true),
      HrField('contractEnd', 'Hợp đồng hết hạn', kind: 'date', value: '${p['contractEnd']}', half: true),
      HrField('insuranceNo', 'Số sổ BHXH', value: '${p['insuranceNo']}', max: 30, half: true),
      HrField('emergency', 'Người liên hệ khẩn cấp', value: '${p['emergency']}', max: 120, hint: 'Tên, quan hệ, số điện thoại'),
      HrField('address', 'Địa chỉ', value: '${p['address']}', max: 200),
      HrField('note', 'Ghi chú', value: '${p['note']}', max: 500, lines: 3),
    ],
    (v) => s.api.post('/api/hr/profiles/${p['userId']}', v),
    'Đã lưu hồ sơ',
    okBtn: 'Lưu hồ sơ',
    note: 'Chỉ Nhân sự và quản trị viên xem được hồ sơ này. Ngày sinh dùng để nhắc sinh nhật cho cả công ty (chỉ hiện ngày và tháng).',
  );

  // ------------------------------------------------ Ca làm
  List<Widget> _shifts(Map d) {
    final n = context.neo;
    final shifts = (d['shifts'] as List).cast<Map>();
    final members = (d['members'] as List).cast<Map>();
    final base = d['base'] as Map;
    if (!shifts.any((x) => '${x['id']}' == _shTo)) _shTo = '';
    Color col(Object? h) => RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch('$h') ? Color(int.parse('FF${'$h'.substring(1)}', radix: 16)) : n.acc;
    return [
      hrPanel(
        context,
        title: 'Ca làm',
        trailing: FilledButton.icon(onPressed: () => _editShift(null), icon: const Icon(Icons.add, size: 18), label: const Text('Thêm ca')),
        children: [
          Text(
            'Người chưa xếp ca theo giờ chung của công ty: ${base['start']} – ${base['end']}. Đi muộn / về sớm tính theo ca của từng người. Ban lãnh đạo không chấm công nên không có ở đây.',
            style: TextStyle(color: n.mut, fontSize: 13),
          ),
          const SizedBox(height: 12),
          if (shifts.isEmpty) Text('Chưa có ca nào. Ví dụ: Ca sáng 06:00–14:00, Ca chiều 14:00–22:00.', style: TextStyle(color: n.mut)),
          LayoutBuilder(
            builder: (context, c) {
              final cols = (c.maxWidth / 200).floor().clamp(1, 6);
              final w = (c.maxWidth - 10 * (cols - 1)) / cols;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final x in shifts)
                    Container(
                      width: w,
                      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
                      decoration: BoxDecoration(
                        color: n.card,
                        borderRadius: BorderRadius.circular(12),
                        border: Border(
                          left: BorderSide(color: col(x['color']), width: 4),
                          top: BorderSide(color: n.line),
                          right: BorderSide(color: n.line),
                          bottom: BorderSide(color: n.line),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('${x['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                Text('${x['start']} – ${x['end']}'),
                                Text('${x['members']} người', style: TextStyle(color: n.mut, fontSize: 12)),
                              ],
                            ),
                          ),
                          IconButton(tooltip: 'Sửa ca', onPressed: () => _editShift(x), icon: const Icon(Icons.edit_outlined, size: 18)),
                          IconButton(tooltip: 'Xoá ca', onPressed: () => _delShift(x), icon: const Icon(Icons.delete_outline, size: 18)),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
      hrPanel(
        context,
        title: 'Xếp ca',
        trailing: Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('${_sel.length} người đã chọn', style: TextStyle(color: n.mut)),
            SizedBox(
              width: 230,
              child: DropdownButtonFormField<String>(
                key: ValueKey(shifts.map((x) => x['id']).join(',')),
                initialValue: _shTo,
                isExpanded: true,
                decoration: const InputDecoration(isDense: true),
                items: [
                  const DropdownMenuItem(value: '', child: Text('Giờ chung công ty')),
                  for (final x in shifts)
                    DropdownMenuItem(
                      value: '${x['id']}',
                      child: Text('${x['name']} (${x['start']}–${x['end']})', overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => _shTo = v ?? '',
              ),
            ),
            FilledButton(onPressed: _assign, child: const Text('Xếp ca')),
          ],
        ),
        children: [
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: members.isNotEmpty && members.every((x) => _sel.contains(x['userId'])),
            onChanged: (v) => setState(() => v == true ? _sel.addAll(members.map((x) => x['userId'] as int)) : _sel.clear()),
            title: Text(
              'Chọn tất cả',
              style: TextStyle(color: n.mut, fontWeight: FontWeight.w600),
            ),
          ),
          for (final x in members)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _sel.contains(x['userId']),
              onChanged: (v) => setState(() => v == true ? _sel.add(x['userId'] as int) : _sel.remove(x['userId'])),
              secondary: x['shiftId'] != null ? HrChip('${shifts.where((y) => y['id'] == x['shiftId']).firstOrNull?['name'] ?? ''}') : Text('Giờ chung', style: TextStyle(color: n.faint)),
              title: Row(
                children: [
                  Avatar(s, s.userById(x['userId'] as int), size: 26),
                  const SizedBox(width: 8),
                  Expanded(child: Text('${x['name']}', overflow: TextOverflow.ellipsis)),
                ],
              ),
              subtitle: Text(_dept(x['deptId'])),
            ),
        ],
      ),
    ];
  }

  void _editShift(Map? x) => _form(
    x == null ? 'Thêm ca' : 'Sửa ca',
    [
      HrField('name', 'Tên ca', value: '${x?['name'] ?? ''}', max: 40, required: true, hint: 'Ca sáng'),
      HrField('start', 'Bắt đầu', kind: 'time', value: '${x?['start'] ?? '08:00'}', half: true, required: true),
      HrField('end', 'Kết thúc', kind: 'time', value: '${x?['end'] ?? '17:00'}', half: true, required: true),
      HrField('color', 'Màu', kind: 'color', value: '${x?['color'] ?? '#D0313A'}'),
    ],
    (v) => s.api.post('/api/hr/shifts', {...v, 'id': ?x?['id']}),
    'Đã lưu ca',
  );

  Future<void> _delShift(Map x) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Xoá ${x['name']}?'),
        content: const Text('Người đang ở ca này sẽ về giờ chung công ty.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Thôi')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Xoá')),
        ],
      ),
    );
    if (ok == true) _call(s.api.post('/api/hr/shifts', {'delete': x['id']}), 'Đã xoá ca');
  }

  Future<void> _assign() async {
    if (_sel.isEmpty) return hrToast(context, 'Chọn người cần xếp ca');
    try {
      final r = await s.api.post('/api/hr/shifts/assign', {'userIds': _sel.toList(), 'shiftId': _shTo.isEmpty ? null : int.parse(_shTo)}) as Map;
      _sel.clear();
      if (mounted) hrToast(context, 'Đã xếp ca cho ${r['n']} người');
      _load();
    } on ApiError catch (e) {
      if (mounted) hrToast(context, e.message);
    }
  }

  // ------------------------------------------------ Lương (tham khảo)
  List<Widget> _payroll(Map d) {
    final n = context.neo;
    final rows = (d['rows'] as List).cast<Map>();
    final none = rows.where((r) => r['set'] != true).length;
    final month = d['month'] as String;
    String dash(num v, String t) => v == 0 ? '—' : t;
    Widget stat(String k, String v) => Container(
      width: 200,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(k, style: TextStyle(color: n.mut, fontSize: 12.5)),
          Text(v, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        ],
      ),
    );
    void month0(int k) {
      setState(() {
        _month = shiftMonth(_month, k);
        _d = null;
      });
      _load();
    }

    return [
      hrPanel(
        context,
        title: 'Bảng lương tháng ${month.substring(5)}/${month.substring(0, 4)}',
        trailing: Wrap(
          spacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            IconButton(tooltip: 'Tháng trước', onPressed: () => month0(-1), icon: const Icon(Icons.chevron_left)),
            Text(monthName(_month), style: const TextStyle(fontWeight: FontWeight.w700)),
            IconButton(tooltip: 'Tháng sau', onPressed: () => month0(1), icon: const Icon(Icons.chevron_right)),
            OutlinedButton.icon(onPressed: () => _csv('payroll'), icon: const Icon(Icons.download, size: 16), label: const Text('Xuất CSV')),
          ],
        ),
        children: [
          Wrap(spacing: 10, runSpacing: 10, children: [stat('Ngày công chuẩn', '${d['std']}'), stat('Tổng thực nhận', vnd(d['total'] as num)), stat('Chưa nhập lương', '$none người')]),
          const SizedBox(height: 12),
          Text(
            '${d['partial'] == true ? 'Tháng chưa hết: số ngày công mới tính đến hôm nay. ' : ''}Lương = lương cơ bản ÷ ngày công chuẩn × ngày công được trả (đi làm, làm từ xa, công tác, nghỉ phép, nghỉ ốm) + phụ cấp + tăng ca đã duyệt − khoản trừ cố định. Chưa tính thuế TNCN; đây là bảng tham khảo, kế toán kiểm lại trước khi trả.',
            style: TextStyle(color: n.mut, fontSize: 13),
          ),
        ],
      ),
      hrPanel(
        context,
        children: [
          _RTable(
            const [('Nhân viên', 3), ('Lương cơ bản', 2), ('Công', 1), ('Nghỉ KL / vắng', 1), ('Muộn', 1), ('Tăng ca', 2), ('Phụ cấp', 2), ('Khoản trừ', 2), ('Thực nhận', 2), ('', 0)],
            minWide: 1100,
            [
              for (final r in rows)
                [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Avatar(s, s.userById(r['userId'] as int), size: 26),
                      Text('${r['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      if (r['leader'] == true) const HrChip('Lãnh đạo'),
                    ],
                  ),
                  r['set'] == true ? Text(vnd(r['base'] as num)) : Text('Chưa nhập', style: TextStyle(color: n.faint)),
                  Text('${r['paidDays']}/${d['std']}'),
                  Text(dash((r['unpaid'] as num) + (r['absent'] as num), '${(r['unpaid'] as num) + (r['absent'] as num)}')),
                  Text(dash(r['late'] as num, '${r['late']} lần · ${r['lateMin']}′')),
                  Text(dash(r['otMin'] as num, '${fnum(((r['otMin'] as num) / 6).round() / 10)} giờ · ${vnd(r['ot'] as num)}')),
                  Text(dash(r['allowance'] as num, vnd(r['allowance'] as num))),
                  Text(dash(r['deduct'] as num, '−${vnd(r['deduct'] as num)}')),
                  Text(vnd(r['net'] as num), style: const TextStyle(fontWeight: FontWeight.w800)),
                  OutlinedButton.icon(onPressed: () => _salary(r), icon: const Icon(Icons.edit_outlined, size: 16), label: const Text('Lương')),
                ],
            ],
          ),
        ],
      ),
    ];
  }

  void _salary(Map r) => _form(
    'Lương của ${r['name']}',
    [
      HrField('base', 'Lương cơ bản / tháng (đồng)', kind: 'money', value: '${r['base']}', hint: '10.000.000'),
      HrField('allowance', 'Phụ cấp / tháng', kind: 'money', value: '${r['allowance']}', half: true, hint: 'Ăn trưa, xăng xe…'),
      HrField('deduct', 'Khoản trừ cố định / tháng', kind: 'money', value: '${r['deduct']}', half: true, hint: 'BHXH phần người lao động…'),
      HrField('otRate', 'Hệ số tăng ca', kind: 'num', value: '${r['otRate'] ?? 1.5}'),
    ],
    (v) => s.api.post('/api/hr/payroll/salary', {'userId': r['userId'], ...v}),
    'Đã lưu lương',
    note: 'Áp dụng cho mọi tháng. Chỉ Nhân sự và quản trị viên thấy.',
  );

  // ------------------------------------------------ Xuất CSV (giống hrCsv của web)
  Future<void> _csv(String kind) async {
    final d = _d!;
    late String name;
    late List<List<Object?>> rows;
    if (kind == 'payroll') {
      name = 'bang-luong-${d['month']}.csv';
      rows = [
        [
          'Nhân viên',
          'Phòng ban',
          'Lương cơ bản',
          'Ngày công chuẩn',
          'Ngày công được trả',
          'Nghỉ không lương',
          'Vắng',
          'Số lần muộn',
          'Phút muộn',
          'Phút tăng ca',
          'Tiền tăng ca',
          'Phụ cấp',
          'Khoản trừ',
          'Thực nhận',
        ],
        for (final r in (d['rows'] as List).cast<Map>())
          [r['name'], _dept(r['deptId']), r['base'], d['std'], r['paidDays'], r['unpaid'], r['absent'], r['late'], r['lateMin'], r['otMin'], r['ot'], r['allowance'], r['deduct'], r['net']],
      ];
    } else {
      final ct = (d['contractTypes'] as Map).cast<String, String>();
      name = 'ho-so-nhan-vien.csv';
      rows = [
        ['Nhân viên', 'Email', 'Phòng ban', 'Ngày vào làm', 'Ngày sinh', 'Loại hợp đồng', 'Hết hạn', 'SĐT', 'Số sổ BHXH', 'Địa chỉ', 'Liên hệ khẩn cấp', 'Ghi chú'],
        for (final p in (d['profiles'] as List).cast<Map>())
          [
            p['name'],
            p['email'],
            _dept(p['deptId']),
            '${p['startDate']}'.isNotEmpty ? p['startDate'] : p['joined'],
            p['birthday'],
            ct[p['contractType']] ?? '',
            p['contractEnd'],
            p['phone'],
            p['insuranceNo'],
            p['address'],
            p['emergency'],
            p['note'],
          ],
      ];
    }
    final text = '﻿${hrCsvText(rows)}';
    try {
      final saved = await FilePicker.saveFile(fileName: name, bytes: utf8.encode(text), mimeType: 'text/csv');
      if (saved != null && mounted) hrToast(context, 'Đã lưu $name');
    } catch (_) {
      if (mounted) hrToast(context, 'Không lưu được tệp');
    }
  }
}

/// CSV: mọi ô trong ngoặc kép, dấu " nhân đôi, xuống dòng CRLF (Excel mở đúng tiếng Việt nhờ BOM).
String hrCsvText(List<List<Object?>> rows) => rows.map((r) => r.map((v) => '"${'${v ?? ''}'.replaceAll('"', '""')}"').join(',')).join('\r\n');

/// Bảng .rtable của web: máy tính là bảng cột co giãn; màn hẹp thành thẻ có nhãn từng ô (không cuộn ngang).
class _RTable extends StatelessWidget {
  const _RTable(this.cols, this.rows, {this.minWide = 900});
  final List<(String, int)> cols; // nhãn, độ rộng tương đối (0 = cột nút)
  final List<List<Widget>> rows;
  final double minWide;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth >= minWide) {
          Widget line(List<Widget> cells) => Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: n.line)),
            ),
            child: Row(
              children: [
                for (var i = 0; i < cols.length; i++)
                  cols[i].$2 == 0
                      ? cells[i]
                      : Expanded(
                          flex: cols[i].$2,
                          child: Padding(padding: const EdgeInsets.only(right: 10), child: cells[i]),
                        ),
              ],
            ),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              line([
                for (final h in cols)
                  h.$2 == 0
                      ? const SizedBox(width: 96)
                      : Text(
                          h.$1,
                          style: TextStyle(color: n.mut, fontSize: 12.5, fontWeight: FontWeight.w700),
                        ),
              ]),
              for (final r in rows)
                line([
                  for (var i = 0; i < r.length; i++)
                    cols[i].$2 == 0
                        ? SizedBox(
                            width: 96,
                            child: Align(alignment: Alignment.centerRight, child: r[i]),
                          )
                        : r[i],
                ]),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final r in rows)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: n.card,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: n.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    r.first,
                    const SizedBox(height: 8),
                    for (var i = 1; i < r.length; i++)
                      if (cols[i].$1.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 120,
                                child: Text(cols[i].$1, style: TextStyle(color: n.mut, fontSize: 13)),
                              ),
                              Expanded(
                                child: Align(alignment: Alignment.centerLeft, child: r[i]),
                              ),
                            ],
                          ),
                        ),
                    for (var i = 1; i < r.length; i++)
                      if (cols[i].$1.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Align(alignment: Alignment.centerLeft, child: r[i]),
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
