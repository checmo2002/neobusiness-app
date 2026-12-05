import 'dart:async';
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
import 'jobs.dart';
import 'settings.dart' show QrView;
import 'requests.dart' show vnd, vnDay, fmtDay, fnum, monthName;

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

  List<(String, String, String)> get _tabs => [
    ('join', 'Chờ duyệt', 'check'),
    ('invite', 'Link mời', 'link'),
    if (_on('jobs')) ('jobs', 'Tuyển dụng', 'briefcase'),
    ('profiles', 'Hồ sơ', 'user'),
    if (_on('attendance')) ('shifts', 'Ca làm', 'clock'),
    if (_on('money')) ('payroll', 'Lương', 'coin'),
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

  Future<void> _form(String title, List<HrField> fields, Future<dynamic> Function(Map<String, String>) submit, String ok, {String okBtn = 'Lưu', String? note, String? icon, String? okIcon}) async {
    final r = await showHrForm(context, HrFormDialog(title: title, fields: fields, submit: submit, ok: okBtn, note: note, icon: icon, okIcon: okIcon));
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HrHeader('users', 'Nhân sự', 'Mời và duyệt người mới, tuyển dụng, hồ sơ${_on('attendance') ? ', ca làm' : ''}${_on('money') ? ', lương' : ''}', pad: 24, store: s),
        HrTabs(_tabs, _tab, _go, pad: 24, badges: {'join': _pending}),
        Expanded(
          child: _tab == 'jobs'
              ? HrJobs(s, pad: attBodyPad(context).left)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: attBodyPad(context),
                    children: [
                      if (_err != null) Text(_err!, style: TextStyle(color: n.bad, fontSize: 14, fontWeight: FontWeight.w600)),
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
  }

  Widget _rich(String a, String b, String c, Color col, [double fs = 15]) => Text.rich(
    TextSpan(
      children: [
        TextSpan(text: a),
        TextSpan(text: b, style: const TextStyle(fontWeight: FontWeight.w700)),
        TextSpan(text: c),
      ],
    ),
    style: TextStyle(color: col, fontSize: fs, height: 1.35),
  );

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
          if (pending.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 11), child: _rich('Chưa có ai xin vào. Gửi link mời ở tab ', 'Link mời', '.', n.mut)),
          ...hrRows([
            for (final r in pending)
              _joinRow(r, [
                Btn('Nhận vào…', kind: BtnKind.good, small: true, icon: 'check', iconSize: 14, onTap: () => _approve(r)),
                Btn('Từ chối', small: true, onTap: () => _reject(r)),
              ]),
          ]),
          SizedBox(height: pending.isEmpty ? 1 : 12),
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
      icon: 'users',
      okIcon: 'check',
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
    icon: 'x',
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
    final label = hrField(
      context,
      'Ghi chú (để bạn nhớ link này gửi cho ai)',
      TextField(controller: _invLabel, maxLength: 80, style: hrInputText.copyWith(color: n.tx), decoration: hrInput(context, hint: 'Ví dụ: Tuyển đợt tháng 12')),
    );
    final dept = hrField(context, 'Gợi ý phòng ban', HrSelect(_invDept, {'': 'Không', ..._deptOpts(lead: false)}, (v) => _invDept = v));
    final days = hrField(context, 'Hết hạn sau', HrSelect(_invDays, const {'7': '7 ngày', '30': '30 ngày', '0': 'Không hết hạn'}, (v) => _invDays = v));
    final go = Btn(
      'Tạo link',
      kind: BtnKind.primary,
      icon: 'link',
      height: 44,
      onTap: () => _call(
        s.api.post('/api/hr/invites', {'label': _invLabel.text, 'deptId': _invDept.isEmpty ? null : int.parse(_invDept), 'days': int.parse(_invDays)}).then((_) => _invLabel.clear()),
        'Đã tạo link mời',
      ),
    );
    return [
      hrPanel(
        context,
        gap: 0,
        title: 'Tạo link mời',
        children: [
          _rich('Gửi link (Zalo, email…) hoặc cho quét mã QR. Người nhận tạo tài khoản cá nhân rồi bấm xin vào; bạn duyệt ở tab ', 'Chờ duyệt', '.', n.mut),
          const SizedBox(height: 12),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, c) => c.maxWidth >= 200 + 200 + 160 + 110 + 36
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(child: label),
                      const SizedBox(width: 10),
                      SizedBox(width: 200, child: dept),
                      const SizedBox(width: 10),
                      SizedBox(width: 160, child: days),
                      const SizedBox(width: 10),
                      go,
                    ],
                  )
                : Wrap(
                    spacing: 10,
                    runSpacing: 14,
                    crossAxisAlignment: WrapCrossAlignment.end,
                    children: [
                      SizedBox(width: c.maxWidth, child: label),
                      SizedBox(width: c.maxWidth >= 370 ? 200 : c.maxWidth, child: dept),
                      SizedBox(width: c.maxWidth >= 370 ? 160 : c.maxWidth, child: days),
                      go,
                    ],
                  ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      if (act.isEmpty) Text('Chưa có link mời nào đang dùng.', style: TextStyle(color: n.mut)),
      LayoutBuilder(
        builder: (context, c) {
          final cols = ((c.maxWidth + 16) / (360 + 16)).floor().clamp(1, 6);
          final w = (c.maxWidth - 16 * (cols - 1)) / cols;
          return Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [for (final i in act) SizedBox(width: w, child: _inviteCard(i))],
          );
        },
      ),
    ];
  }

  Widget _inviteCard(Map i) {
    final n = context.neo;
    final url = '${s.api.baseUrl}/join/${i['code']}';
    final meta = [if (i['deptId'] != null) 'Phòng ${_dept(i['deptId'])}', i['expiresAt'] != null ? 'hết hạn ${hrDate(i['expiresAt'] as int)}' : 'không hết hạn', '${i['uses']} lượt mở'].join(' · ');
    return hrPanel(
      context,
      gap: 0,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            QrView(url, size: 120, pad: 6, label: 'Mã QR của link mời'),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${i['label']}'.isEmpty ? 'Link mời' : '${i['label']}', style: TextStyle(fontWeight: FontWeight.w700, color: n.tx)),
                  const SizedBox(height: 3),
                  Text(meta, style: TextStyle(color: n.mut, fontSize: 12.5)),
                  const SizedBox(height: 7),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    decoration: BoxDecoration(color: n.bg, borderRadius: BorderRadius.circular(8), border: Border.all(color: n.line)),
                    child: SelectableText(url, style: TextStyle(fontFamily: 'monospace', fontFamilyFallback: const ['BeVietnamPro'], fontSize: 12, color: n.tx)),
                  ),
                  const SizedBox(height: 11),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Btn(
                        'Chép link',
                        icon: 'copy',
                        iconSize: 14,
                        small: true,
                        onTap: () async {
                          await Clipboard.setData(ClipboardData(text: url));
                          if (mounted) hrToast(context, 'Đã chép link');
                        },
                      ),
                      Btn('Tắt link', small: true, onTap: () => _call(s.api.post('/api/hr/invites/${i['id']}/disable'), 'Đã tắt link')),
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
  (String, String?) _remind(Map r) {
    final k = r['inDays'] as int, day = r['day'] as String;
    if (r['kind'] == 'birthday') {
      return (
        'Sinh nhật ${k == 0
            ? 'hôm nay 🎂'
            : k == 1
            ? 'ngày mai'
            : 'sau $k ngày (${fmtDay(day)})'}',
        'gift',
      );
    }
    return ('Hợp đồng ${r['type'] ?? ''} hết hạn ${k == 0 ? 'hôm nay' : 'sau $k ngày (${fmtDay(day)})'}', null);
  }

  List<Widget> _profiles(Map d) {
    final n = context.neo;
    final ct = (d['contractTypes'] as Map).cast<String, String>();
    final all = (d['profiles'] as List).cast<Map>();
    final q = foldVi(_pq);
    final rows = all.where((p) => q.isEmpty || foldVi('${p['name']} ${p['email']} ${p['phone']}').contains(q)).toList();
    final reminders = (d['reminders'] as List).cast<Map>();
    final today = vnDay();
    Widget faint(String v) => Text(v.isEmpty ? '—' : v, style: TextStyle(color: v.isEmpty ? n.faint : n.tx, fontSize: 14));
    Widget t(String v) => Text(v, style: TextStyle(color: n.tx, fontSize: 14));
    return [
      if (reminders.isNotEmpty)
        hrPanel(
          context,
          gap: 0,
          title: 'Sắp tới',
          icon: 'bell',
          children: [
            ...hrRows([
              for (final r in reminders)
                (first) => HrRow(
                  divider: !first,
                  leading: Avatar(s, s.userById(r['userId'] as int), size: 34),
                  title: '${r['name']}',
                  sub: _remind(r).$1,
                  subIcon: _remind(r).$2,
                  actions: [if (r['kind'] == 'contract') const HrChip('Gia hạn?', tone: 'warn')],
                ),
            ]),
          ],
        ),
      hrPanel(
        context,
        gap: 0,
        title: 'Hồ sơ nhân viên · ${all.length}',
        trailing: Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: isPhone(context) ? 200 : 280,
              child: TextField(
                style: hrInputText.copyWith(color: n.tx),
                decoration: hrInput(context, hint: 'Tìm tên, email, số điện thoại'),
                onChanged: (v) => setState(() => _pq = v),
              ),
            ),
            Btn('Xuất CSV', icon: 'download', iconSize: 14, small: true, onTap: () => _csv('profiles')),
          ],
        ),
        children: [
          const SizedBox(height: 12),
          HrTable(
            const ['Nhân viên', 'Phòng ban', 'Ngày vào làm', 'Sinh nhật', 'Hợp đồng', 'Hết hạn', 'SĐT', ''],
            [
              for (final p in rows)
                [
                  Row(
                    children: [
                      Avatar(s, s.userById(p['userId'] as int), size: 30),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${p['name']}', style: TextStyle(fontWeight: FontWeight.w700, color: n.tx, fontSize: 14)),
                            Text('${p['email']}', style: TextStyle(color: n.faint, fontSize: 12), overflow: TextOverflow.ellipsis),
                          ],
                        ),
                      ),
                    ],
                  ),
                  t(_dept(p['deptId'])),
                  t(dmy('${p['startDate']}'.isNotEmpty ? '${p['startDate']}' : '${p['joined']}')),
                  faint(dmy('${p['birthday']}')),
                  t(ct[p['contractType']] ?? '—'),
                  '${p['contractEnd']}'.isEmpty
                      ? faint('')
                      : '${p['contractEnd']}'.compareTo(today) < 0
                      ? Align(alignment: Alignment.centerLeft, child: HrChip(dmy('${p['contractEnd']}'), tone: 'bad'))
                      : t(dmy('${p['contractEnd']}')),
                  t('${p['phone']}'.isEmpty ? '—' : '${p['phone']}'),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Btn('Sửa', icon: 'edit', iconSize: 14, small: true, onTap: () => _editProfile(p, ct)),
                  ),
                ],
            ],
          ),
        ],
      ),
    ];
  }

  void _editProfile(Map p, Map<String, String> ct) => _form(
    'Hồ sơ ${p['name']}',
    icon: 'user',
    [
      HrField('birthday', 'Ngày sinh', kind: 'date', value: '${p['birthday']}', row: 1),
      HrField('phone', 'Số điện thoại', value: '${p['phone']}', max: 30, row: 1),
      HrField('startDate', 'Ngày vào làm', kind: 'date', value: '${p['startDate']}'.isNotEmpty ? '${p['startDate']}' : '${p['joined']}', row: 2),
      HrField('contractType', 'Loại hợp đồng', kind: 'select', value: '${p['contractType']}', options: {'': 'Chưa ghi', ...ct}, row: 2),
      HrField('contractEnd', 'Hợp đồng hết hạn', kind: 'date', value: '${p['contractEnd']}', row: 2),
      HrField('insuranceNo', 'Số sổ BHXH', value: '${p['insuranceNo']}', max: 30, row: 3),
      HrField('emergency', 'Người liên hệ khẩn cấp', value: '${p['emergency']}', max: 120, hint: 'Tên, quan hệ, số điện thoại', row: 3, flex: 2),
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
    final allOn = members.isNotEmpty && members.every((x) => _sel.contains(x['userId']));
    Widget check(bool v, ValueChanged<bool> f) => SizedBox(
      width: 16,
      height: 16,
      child: Checkbox(value: v, onChanged: (x) => f(x == true), materialTapTargetSize: MaterialTapTargetSize.shrinkWrap, visualDensity: VisualDensity.compact, side: BorderSide(color: n.mut, width: 1.5)),
    );
    TextStyle th = TextStyle(fontSize: 12, color: n.faint, fontWeight: FontWeight.w600);
    Widget cell(Widget c, {double? w, int flex = 1, bool head = false}) {
      final x = Padding(padding: EdgeInsets.symmetric(horizontal: 10, vertical: head ? 8 : 10), child: c);
      return w != null ? SizedBox(width: w, child: x) : Expanded(flex: flex, child: x);
    }

    return [
      hrPanel(
        context,
        gap: 0,
        title: 'Ca làm',
        trailing: Btn('Thêm ca', kind: BtnKind.primary, icon: 'plus', onTap: () => _editShift(null)),
        children: [
          const SizedBox(height: 8),
          Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'Người chưa xếp ca theo giờ chung của công ty: '),
                TextSpan(text: '${base['start']} – ${base['end']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                const TextSpan(text: '. Đi muộn / về sớm tính theo ca của từng người. Ban lãnh đạo không chấm công nên không có ở đây.'),
              ],
            ),
            style: TextStyle(color: n.mut, fontSize: 13),
          ),
          const SizedBox(height: 12),
          if (shifts.isEmpty) Text('Chưa có ca nào. Ví dụ: Ca sáng 06:00–14:00, Ca chiều 14:00–22:00.', style: TextStyle(color: n.mut)),
          LayoutBuilder(
            builder: (context, c) {
              final cols = ((c.maxWidth + 10) / 210).floor().clamp(1, 12);
              final w = (c.maxWidth - 10 * (cols - 1)) / cols;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final x in shifts)
                    Container(
                      width: w,
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                      decoration: BoxDecoration(
                        color: n.card2,
                        borderRadius: BorderRadius.circular(12),
                        border: Border(left: BorderSide(color: parseHex('${x['color']}') ?? n.acc, width: 4)),
                      ),
                      child: Stack(
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${x['name']}', style: TextStyle(fontWeight: FontWeight.w700, color: n.tx)),
                              const SizedBox(height: 2),
                              Text('${x['start']} – ${x['end']}', style: TextStyle(color: n.tx)),
                              const SizedBox(height: 2),
                              Text('${x['members']} người', style: TextStyle(color: n.mut, fontSize: 12.5)),
                            ],
                          ),
                          Positioned(
                            top: -6,
                            right: -8,
                            child: Row(
                              children: [
                                Ib('edit', iconSize: 15, tip: 'Sửa ca', onTap: () => _editShift(x)),
                                const SizedBox(width: 2),
                                Ib('trash', iconSize: 15, tip: 'Xoá ca', onTap: () => _delShift(x)),
                              ],
                            ),
                          ),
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
        gap: 0,
        title: 'Xếp ca',
        trailing: Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('${_sel.length} người đã chọn', style: TextStyle(color: n.mut)),
            SizedBox(
              width: 220,
              child: HrSelect(_shTo, {'': 'Giờ chung công ty', for (final x in shifts) '${x['id']}': '${x['name']} (${x['start']}–${x['end']})'}, (v) => _shTo = v),
            ),
            Btn('Xếp ca', kind: BtnKind.primary, onTap: _assign),
          ],
        ),
        children: [
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: n.line))),
            child: Row(
              children: [
                cell(check(allOn, (v) => setState(() => v ? _sel.addAll(members.map((x) => x['userId'] as int)) : _sel.clear())), w: 36, head: true),
                cell(Text('Nhân viên', style: th), flex: 4, head: true),
                cell(Text('Phòng ban', style: th), flex: 2, head: true),
                cell(Text('Ca hiện tại', style: th), flex: 2, head: true),
              ],
            ),
          ),
          for (final x in members)
            Container(
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: n.line))),
              child: Row(
                children: [
                  cell(check(_sel.contains(x['userId']), (v) => setState(() => v ? _sel.add(x['userId'] as int) : _sel.remove(x['userId']))), w: 36),
                  cell(
                    Row(
                      children: [
                        Avatar(s, s.userById(x['userId'] as int), size: 26),
                        const SizedBox(width: 4),
                        Flexible(child: Text('${x['name']}', overflow: TextOverflow.ellipsis, style: TextStyle(color: n.tx, fontSize: 14))),
                      ],
                    ),
                    flex: 4,
                  ),
                  cell(Text(_dept(x['deptId']), style: TextStyle(color: n.tx, fontSize: 14)), flex: 2),
                  cell(
                    Align(
                      alignment: Alignment.centerLeft,
                      child: x['shiftId'] != null ? HrChip('${shifts.where((y) => y['id'] == x['shiftId']).firstOrNull?['name'] ?? ''}') : Text('Giờ chung', style: TextStyle(color: n.faint, fontSize: 14)),
                    ),
                    flex: 2,
                  ),
                ],
              ),
            ),
        ],
      ),
    ];
  }

  void _editShift(Map? x) => _form(
    x == null ? 'Thêm ca' : 'Sửa ca',
    icon: 'clock',
    [
      HrField('name', 'Tên ca', value: '${x?['name'] ?? ''}', max: 40, required: true, hint: 'Ca sáng'),
      HrField('start', 'Bắt đầu', kind: 'time', value: '${x?['start'] ?? '08:00'}', row: 1, flex: 3, required: true),
      HrField('end', 'Kết thúc', kind: 'time', value: '${x?['end'] ?? '17:00'}', row: 1, flex: 3, required: true),
      HrField('color', 'Màu', kind: 'color', value: '${x?['color'] ?? '#D0313A'}', row: 1, flex: 1),
    ],
    (v) => s.api.post('/api/hr/shifts', {...v, 'id': ?x?['id']}),
    'Đã lưu ca',
  );

  Future<void> _delShift(Map x) async {
    final n = context.neo;
    final ok = await showWebModal<bool>(
      context,
      maxWidth: 460,
      builder: (c) => ModalBody(
        title: 'Xoá ${x['name']}?',
        children: [
          const SizedBox(height: 12),
          Text('Người đang ở ca này sẽ về giờ chung công ty.', style: TextStyle(color: n.mut)),
          formActions([Btn('Thôi', onTap: () => Navigator.pop(c)), Btn('Xoá', kind: BtnKind.danger, onTap: () => Navigator.pop(c, true))]),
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
    Widget t(String v, {bool b = false}) => Text(v, style: TextStyle(color: n.tx, fontSize: 14, fontWeight: b ? FontWeight.w700 : FontWeight.w400));
    Widget stat(String k, String v) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(k, style: TextStyle(color: n.mut, fontSize: 12.5)),
          const SizedBox(height: 2),
          Text(v, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: n.tx)),
        ],
      ),
    );
    Future<void> pick() async {
      final cur = DateTime(int.parse(month.substring(0, 4)), int.parse(month.substring(5, 7)));
      final d = await showDatePicker(context: context, initialDate: cur, firstDate: DateTime(2020), lastDate: DateTime(2100), initialDatePickerMode: DatePickerMode.year);
      if (d == null) return;
      setState(() {
        _month = '${d.year}-${d.month.toString().padLeft(2, '0')}';
        _d = null;
      });
      _load();
    }

    return [
      hrPanel(
        context,
        gap: 0,
        title: 'Bảng lương tháng ${month.substring(5)}/${month.substring(0, 4)}',
        trailing: Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: pick,
                child: Container(
                  width: 180,
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(color: n.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: n.line)),
                  child: Row(
                    children: [
                      Expanded(child: Text(monthName(_month), style: hrInputText.copyWith(color: n.tx))),
                      NeoIcon('calendar', size: 16, color: n.tx),
                    ],
                  ),
                ),
              ),
            ),
            Btn('Xuất CSV', icon: 'download', iconSize: 14, small: true, onTap: () => _csv('payroll')),
          ],
        ),
        children: [
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, c) {
              final cols = ((c.maxWidth + 10) / 180).floor().clamp(1, 3);
              final w = (c.maxWidth - 10 * (cols - 1)) / cols;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final x in [stat('Ngày công chuẩn', '${d['std']}'), stat('Tổng thực nhận', vnd(d['total'] as num)), stat('Chưa nhập lương', '$none người')]) SizedBox(width: w, child: x),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Text.rich(
            TextSpan(
              children: [
                if (d['partial'] == true) const TextSpan(text: 'Tháng chưa hết:', style: TextStyle(fontWeight: FontWeight.w700)),
                TextSpan(
                  text:
                      '${d['partial'] == true ? ' số ngày công mới tính đến hôm nay. ' : ''}Lương = lương cơ bản ÷ ngày công chuẩn × ngày công được trả (đi làm, làm từ xa, công tác, nghỉ phép, nghỉ ốm) + phụ cấp + tăng ca đã duyệt − khoản trừ cố định. Chưa tính thuế TNCN; đây là bảng tham khảo, kế toán kiểm lại trước khi trả.',
                ),
              ],
            ),
            style: TextStyle(color: n.mut, fontSize: 13),
          ),
        ],
      ),
      hrPanel(
        context,
        gap: 0,
        children: [
          HrTable(
            const ['Nhân viên', 'Lương cơ bản', 'Công', 'Nghỉ KL / vắng', 'Muộn', 'Tăng ca', 'Phụ cấp', 'Khoản trừ', 'Thực nhận', ''],
            [
              for (final r in rows)
                [
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Avatar(s, s.userById(r['userId'] as int), size: 26),
                      Text('${r['name']}', style: TextStyle(fontWeight: FontWeight.w700, color: n.tx, fontSize: 14)),
                      if (r['leader'] == true) const Padding(padding: EdgeInsets.only(left: 4), child: HrChip('Lãnh đạo')),
                    ],
                  ),
                  r['set'] == true ? t(vnd(r['base'] as num)) : Text('Chưa nhập', style: TextStyle(color: n.faint, fontSize: 14)),
                  t('${r['paidDays']}/${d['std']}'),
                  t(dash((r['unpaid'] as num) + (r['absent'] as num), '${(r['unpaid'] as num) + (r['absent'] as num)}')),
                  t(dash(r['late'] as num, '${r['late']} lần · ${r['lateMin']}′')),
                  t(dash(r['otMin'] as num, '${fnum(((r['otMin'] as num) / 6).round() / 10)} giờ · ${vnd(r['ot'] as num)}')),
                  t(dash(r['allowance'] as num, vnd(r['allowance'] as num))),
                  t(dash(r['deduct'] as num, '−${vnd(r['deduct'] as num)}')),
                  t(vnd(r['net'] as num), b: true),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Btn('Lương', icon: 'edit', iconSize: 14, small: true, onTap: () => _salary(r)),
                  ),
                ],
            ],
          ),
        ],
      ),
    ];
  }

  void _salary(Map r) => _form(
    'Lương của ${r['name']}',
    icon: 'coin',
    [
      HrField('base', 'Lương cơ bản / tháng (đồng)', kind: 'money', value: '${r['base']}', hint: '10.000.000'),
      HrField('allowance', 'Phụ cấp / tháng', kind: 'money', value: '${r['allowance']}', row: 1, flex: 4, hint: 'Ăn trưa, xăng xe…'),
      HrField('deduct', 'Khoản trừ cố định / tháng', kind: 'money', value: '${r['deduct']}', row: 1, flex: 4, hint: 'BHXH phần người lao động…'),
      HrField('otRate', 'Hệ số tăng ca', kind: 'num', value: '${r['otRate'] ?? 1.5}', row: 1, flex: 3),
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

