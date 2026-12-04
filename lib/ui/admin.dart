import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart';
import 'company_settings.dart';

const leadPositions = ['chu_tich', 'pho_chu_tich', 'tong_giam_doc', 'pho_tong_giam_doc', 'thanh_vien_bld'];
const deptPositions = ['truong_phong', 'pho_phong', 'truong_nhom', 'nhan_vien'];

const _act = {
  'setup': 'Thiết lập công ty',
  'login': 'Đăng nhập',
  'login-password-ok': 'Đúng mật khẩu, chờ mã 2 lớp',
  'password-change': 'Đổi mật khẩu',
  '2fa-on': 'Bật xác thực 2 lớp',
  '2fa-off': 'Tắt xác thực 2 lớp',
  'dept-create': 'Tạo phòng ban',
  'channel-create': 'Tạo kênh',
  'user-create': 'Cấp tài khoản',
  'user-reset': 'Cấp lại mật khẩu',
  'user-update': 'Sửa tài khoản',
  'user-attach': 'Thêm tài khoản dùng chung',
  'company-signup': 'Đăng ký công ty',
  'platform-setup': 'Thiết lập nền tảng',
  'verify-request': 'Gửi yêu cầu xác minh',
  'verify-approve': 'Được xác minh',
  'verify-reject': 'Bị từ chối xác minh',
  'verify-revoke': 'Bị thu hồi tích',
  'plan-change': 'Đổi gói',
  'company-profile': 'Sửa hồ sơ công ty',
  'dept-profile': 'Sửa giao diện phòng ban',
};

const _roles = [
  ('Nhân viên', 'Chat, Lịch, Công việc, Chấm công và đơn từ, Kho file. Hợp đồng nếu phòng được bật.'),
  ('Trưởng nhóm', 'Như nhân viên, thêm: giao việc cho người trong phòng, lên lịch và kế hoạch của phòng.'),
  ('Trưởng, phó phòng', 'Như trưởng nhóm, thêm: duyệt đơn và xem bảng công của phòng, xem hợp đồng của phòng, sửa kênh và giao diện phòng.'),
  ('Nhân sự (tích "Nhân sự")', 'Thêm: bảng công cả công ty, sửa công, duyệt mọi đơn, cài đặt chấm công, màn hình mã QR.'),
  ('Ban lãnh đạo', 'Không chấm công. Thấy mọi phòng ban, Bảng công, duyệt đơn, Hợp đồng của cả công ty, Dashboard Chủ tịch (gói Cao cấp).'),
  ('Quản trị viên', 'Thêm: Quản trị công ty (tài khoản, phòng ban, phân quyền), Gói và xác minh, thanh toán.'),
];

String _when(int ms) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${hhmm(t)} ${t.day}/${t.month}/${t.year}';
}

/// Chức vụ hợp với loại phòng ban (posOptions của web): sai bộ thì về mặc định.
List<String> positionsFor(Store s, Object? deptId) => s.departments.where((d) => d['id'] == deptId).firstOrNull?['kind'] == 'leadership' ? leadPositions : deptPositions;
String fitPosition(Store s, Object? deptId, String? sel) {
  final keys = positionsFor(s, deptId);
  return keys.contains(sel) ? sel! : (keys == leadPositions ? 'thanh_vien_bld' : 'nhan_vien');
}

// ---------------------------------------------------------------- Quản trị

/// Mục "Quản trị" (view admin của web, chỉ quản trị viên): Neox, quyền theo chức vụ, thành viên, phòng ban và kênh, nhật ký.
class AdminPage extends StatefulWidget {
  const AdminPage(this.store, {super.key});
  final Store store;
  @override
  State<AdminPage> createState() => _AdminPageState();
}

class _AdminPageState extends State<AdminPage> {
  Store get s => widget.store;
  List<Map<String, dynamic>>? _users;
  List<Map<String, dynamic>> _audit = [];
  final Map<int, Map<String, dynamic>> _draft = {};
  String? _err;
  bool _mail = false;
  (String, String, String)? _tempPw; // tên, email, mật khẩu tạm
  // Neox
  Map<String, dynamic>? _neox;
  String? _neoxErr;
  final _playbook = TextEditingController();
  int _brief = 8;
  bool _remind = true;
  // phòng ban, kênh mới
  final _dName = TextEditingController(), _cName = TextEditingController(), _cTopic = TextEditingController();
  String _dKind = 'normal', _cKind = 'text';
  int? _cDept;

  bool get _admin => s.me['isAdmin'] == true;

  @override
  void initState() {
    super.initState();
    s.addListener(_onStore);
    if (_admin) _load();
  }

  @override
  void dispose() {
    s.removeListener(_onStore);
    for (final c in [_playbook, _dName, _cName, _cTopic]) {
      c.dispose();
    }
    super.dispose();
  }

  late Object _deps = s.departments;
  void _onStore() {
    // phòng ban đổi (loadBootstrap thay danh sách) -> các ô chọn vẽ lại theo
    if (!mounted || identical(_deps, s.departments)) return;
    setState(() => _deps = s.departments);
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([s.api.get('/api/admin/users'), s.api.get('/api/admin/audit'), s.api.get('/api/state')]);
      _users = ((r[0] as Map)['users'] as List).map((u) => (u as Map).cast<String, dynamic>()).toList();
      _audit = ((r[1] as Map)['entries'] as List).map((u) => (u as Map).cast<String, dynamic>()).toList();
      _mail = (r[2] as Map)['mail'] == true;
      _draft.clear();
      _err = null;
    } on ApiError catch (e) {
      _err = e.message;
    }
    if (_neox == null) {
      try {
        _neox = (await s.api.get('/api/company/neox') as Map).cast<String, dynamic>();
        final c = (_neox!['conf'] as Map).cast<String, dynamic>();
        _playbook.text = '${c['playbook'] ?? ''}';
        _brief = (c['brief'] ?? 8) as int;
        _remind = c['remind'] == true;
      } on ApiError catch (e) {
        _neoxErr = e.message;
      }
    }
    if (mounted) setState(() {});
  }

  Future<bool> _call(Future<dynamic> Function() f, [String? ok]) async {
    try {
      await f();
      if (mounted && ok != null) adminToast(context, ok);
      return true;
    } on ApiError catch (e) {
      if (mounted) adminToast(context, e.message, 6000);
      return false;
    }
  }

  Map<String, dynamic> _row(Map<String, dynamic> u) =>
      _draft[u['id'] as int] ??= {'deptId': u['deptId'], 'position': fitPosition(s, u['deptId'], u['position'] as String?), 'isAdmin': u['isAdmin'] == true, 'isHr': u['isHr'] == true};

  Future<void> _userAct(Map<String, dynamic> u, String act) async {
    final id = u['id'];
    if (act == 'invite') {
      await _call(() => s.api.post('/api/admin/users/$id/invite'), 'Đã gửi thư mời tới ${u['email']}');
      return;
    }
    if (act == 'reset') {
      try {
        final r = await s.api.post('/api/admin/users/$id/reset') as Map;
        if (r['emailed'] == true) {
          if (mounted) adminToast(context, 'Đã gửi đường dẫn đặt lại mật khẩu tới ${r['email']}', 6000);
        } else {
          _tempPw = ('${u['name']}', '${u['email']}', '${r['tempPassword']}');
        }
        await _load();
      } on ApiError catch (e) {
        if (mounted) adminToast(context, e.message, 6000);
      }
      return;
    }
    final d = _row(u);
    final body = {...d, 'disabled': act == 'disable' ? true : (act == 'enable' ? false : u['disabled'] == true)};
    if (await _call(() => s.api.post('/api/admin/users/$id/update', body), 'Đã lưu')) {
      await s.loadBootstrap();
      await _load();
    }
  }

  Future<void> _createDept() async {
    if (_dName.text.trim().isEmpty) return adminToast(context, 'Nhập tên phòng ban');
    if (await _call(() => s.api.post('/api/admin/departments', {'name': _dName.text, 'kind': _dKind}), 'Đã tạo phòng ban')) {
      _dName.clear();
      await s.loadBootstrap();
      await _load();
    }
  }

  Future<void> _createChannel() async {
    if (_cName.text.trim().isEmpty) return adminToast(context, 'Nhập tên kênh');
    if (await _call(() => s.api.post('/api/admin/channels', {'name': _cName.text, 'kind': _cKind, 'deptId': _cDept, 'topic': _cTopic.text}), 'Đã tạo kênh')) {
      _cName.clear();
      _cTopic.clear();
      await s.loadBootstrap();
      await _load();
    }
  }

  Future<void> _saveNeox() => _call(() => s.api.post('/api/company/neox', {'playbook': _playbook.text, 'brief': _brief, 'remind': _remind}), 'Đã lưu cài đặt Neox');

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    if (!_admin) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.shield_outlined, size: 44, color: n.faint),
            const SizedBox(height: 10),
            Text('Chỉ quản trị viên công ty mở được trang này.', style: TextStyle(color: n.mut)),
            const SizedBox(height: 10),
            OutlinedButton(onPressed: () => s.go('chat'), child: const Text('Về Chat')),
          ],
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, c) {
        final pad = c.maxWidth >= 760 ? 24.0 : 14.0;
        final wide = c.maxWidth >= 1000;
        Widget gap(Widget w) => Padding(padding: const EdgeInsets.only(bottom: 16), child: w);
        final side = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [gap(_rolesPanel(n)), gap(_joinPanel(n))]);
        return RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: EdgeInsets.fromLTRB(pad, 16, pad, 24),
            children: [
              const PageHead(Icons.shield_outlined, 'Quản trị', 'Phòng ban, kênh, tài khoản nhân viên và nhật ký'),
              const SizedBox(height: 18),
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: gap(_neoxPanel(n))),
                    const SizedBox(width: 16),
                    Expanded(child: side),
                  ],
                )
              else ...[
                gap(_neoxPanel(n)),
                side,
              ],
              if (_err != null) gap(Text(_err!, style: TextStyle(color: n.bad))),
              if (_users == null && _err == null)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                ),
              if (_users != null) ...[gap(_membersPanel(n)), gap(_deptPanel(n)), gap(_auditPanel(n))],
            ],
          ),
        );
      },
    );
  }

  Widget _neoxPanel(Neo n) {
    final hours = [-1, 6, 7, 8, 9, 10];
    return AdminPanel(
      'Neox · trợ lý điều hành AI',
      icon: Icons.auto_awesome,
      note: 'Neox là người quản lý công việc của công ty, không nhận tin nhắn. Ban lãnh đạo ra lệnh cho Neox qua Claude (claude.ai → Connectors, xem Cài đặt → Neox trên Claude): Claude đọc sổ tay quy trình dưới đây, chia việc, giao đúng người dưới tên Neox và báo tiến độ cho bạn. Trên app, Neox tự tóm tắt buổi sáng và nhắc việc.',
      children: _neox == null
          ? [Text(_neoxErr ?? 'Đang tải…', style: TextStyle(color: _neoxErr != null ? n.bad : n.mut))]
          : [
              TextField(
                controller: _playbook,
                minLines: 8,
                maxLines: 16,
                maxLength: 20000,
                decoration: const InputDecoration(
                  labelText: 'Sổ tay quy trình của công ty',
                  helperText: 'Neox đọc cái này để chia việc: loại dự án, hạng mục, số ngày, ai làm',
                  helperMaxLines: 2,
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 16,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 280,
                    child: DropdownButtonFormField<int>(
                      initialValue: hours.contains(_brief) ? _brief : null,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Tóm tắt buổi sáng vào #toàn-công-ty'),
                      items: [for (final h in hours) DropdownMenuItem(value: h, child: Text(h < 0 ? 'Không gửi' : '$h:00 (thứ 2 – thứ 7)'))],
                      onChanged: (v) => setState(() => _brief = v ?? _brief),
                    ),
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 360),
                    child: CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _remind,
                      onChanged: (v) => setState(() => _remind = v ?? false),
                      title: const Text('Nhắn riêng nhắc việc sắp tới hạn (trước 24 giờ) và việc đã trễ', style: TextStyle(fontSize: 14)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(onPressed: _saveNeox, child: const Text('Lưu')),
                  OutlinedButton(
                    onPressed: () {
                      _playbook.text = '${_neox!['defaultPlaybook'] ?? ''}';
                      adminToast(context, 'Đã điền quy trình mẫu, bấm Lưu để giữ');
                    },
                    child: const Text('Dùng lại quy trình mẫu'),
                  ),
                ],
              ),
            ],
    );
  }

  Widget _rolesPanel(Neo n) => AdminPanel(
    'Ai thấy gì',
    note: 'Mục ở cột trái tự đổi theo chức vụ và quyền của từng người.',
    children: [
      for (final (r, t) in _roles)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: '$r  ',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(
                  text: t,
                  style: TextStyle(color: n.mut),
                ),
              ],
            ),
          ),
        ),
      const SizedBox(height: 8),
      Text('Bật / tắt Hợp đồng cho từng phòng: vào Cài đặt công ty → Phòng ban.', style: TextStyle(color: n.mut, fontSize: 13)),
    ],
  );

  Widget _joinPanel(Neo n) => AdminPanel(
    'Thêm người vào công ty',
    note: 'Mỗi người tự đăng ký tài khoản NeoBusiness của mình. Nhân sự gửi link hoặc mã QR mời, người đó bấm vào để xin vào, rồi Nhân sự duyệt và xếp phòng ban. Gói ${s.company['planName'] ?? ''}.',
    children: [
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.icon(onPressed: () => s.go('people'), icon: const Icon(Icons.link, size: 18), label: const Text('Mở Nhân sự → Link mời')),
      ),
    ],
  );

  Widget _membersPanel(Neo n) {
    final users = _users!;
    Widget check(bool v, String label, ValueChanged<bool> on) => Semantics(
      label: label,
      child: Checkbox(value: v, onChanged: (x) => on(x ?? false)),
    );
    Widget chip(String t, [Color? c]) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: (c ?? n.mut).withValues(alpha: .14), borderRadius: BorderRadius.circular(20)),
      child: Text(
        t,
        style: TextStyle(color: c ?? n.mut, fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
    final warn = Theme.of(context).brightness == Brightness.dark ? const Color(0xFFF5B84A) : const Color(0xFFA35F00);
    return AdminPanel(
      'Thành viên (${users.length})',
      children: [
        if (_tempPw != null) _tempBox(n),
        _RTable(
          cols: const [('Người dùng', 3), ('Phòng ban', 2), ('Chức vụ', 2), ('Quản trị', 1), ('Nhân sự', 1), ('Bảo mật', 2), ('', 4)],
          minWide: 1100,
          rows: [
            for (final u in users)
              () {
                final d = _row(u);
                return [
                  Row(
                    children: [
                      Avatar(s, User(u), size: 30),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${u['name']}',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              '${u['email']}',
                              style: TextStyle(color: n.faint, fontSize: 12),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  DropdownButton<int>(
                    isExpanded: true,
                    value: s.departments.any((x) => x['id'] == d['deptId']) ? d['deptId'] as int : null,
                    hint: const Text('Phòng ban'),
                    items: [
                      for (final x in s.departments)
                        DropdownMenuItem(
                          value: x['id'] as int,
                          child: Text('${x['name']}', overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => setState(() {
                      d['deptId'] = v;
                      d['position'] = fitPosition(s, v, null); // đổi phòng thì chọn lại chức vụ
                    }),
                  ),
                  DropdownButton<String>(
                    isExpanded: true,
                    value: fitPosition(s, d['deptId'], d['position'] as String?),
                    items: [
                      for (final k in positionsFor(s, d['deptId']))
                        DropdownMenuItem(
                          value: k,
                          child: Text(positions[k]!, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => setState(() => d['position'] = v),
                  ),
                  Align(alignment: Alignment.centerLeft, child: check(d['isAdmin'] as bool, 'Quyền quản trị hệ thống', (v) => setState(() => d['isAdmin'] = v))),
                  Align(alignment: Alignment.centerLeft, child: check(d['isHr'] as bool, 'Quyền Nhân sự', (v) => setState(() => d['isHr'] = v))),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      if (u['shared'] == true) chip('Dùng chung', n.acct),
                      if (u['disabled'] == true)
                        chip('Đã khoá')
                      else if (u['mustChangePw'] == true)
                        chip('Chưa đổi mật khẩu tạm', warn)
                      else if (u['totpEnabled'] == true)
                        chip('Có 2 lớp', n.good)
                      else
                        chip('Chưa bật 2 lớp'),
                    ],
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    alignment: WrapAlignment.end,
                    children: [
                      OutlinedButton(onPressed: () => _userAct(u, 'save'), child: const Text('Lưu')),
                      if (u['kind'] == null || u['kind'] == 'managed') OutlinedButton(onPressed: () => _userAct(u, 'reset'), child: const Text('Cấp lại mật khẩu')),
                      if (_mail && u['mustChangePw'] == true) OutlinedButton(onPressed: () => _userAct(u, 'invite'), child: const Text('Gửi lại thư mời')),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(foregroundColor: n.bad),
                        onPressed: () => _userAct(u, u['disabled'] == true ? 'enable' : 'disable'),
                        child: Text(u['disabled'] == true ? 'Mở khoá' : 'Khoá'),
                      ),
                    ],
                  ),
                ];
              }(),
          ],
        ),
      ],
    );
  }

  Widget _tempBox(Neo n) {
    final (name, email, pw) = _tempPw!;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Gửi cho $name', style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              IconButton(tooltip: 'Đóng', onPressed: () => setState(() => _tempPw = null), icon: const Icon(Icons.close, size: 18)),
            ],
          ),
          Text('Email: $email · Mật khẩu tạm (chỉ hiện một lần):', style: TextStyle(color: n.mut)),
          const SizedBox(height: 6),
          SelectableText(
            pw,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: 'NeoBusiness\nEmail: $email\nMật khẩu tạm: $pw\nĐịa chỉ: ${s.api.baseUrl}'));
              if (mounted) adminToast(context, 'Đã sao chép');
            },
            child: const Text('Sao chép'),
          ),
        ],
      ),
    );
  }

  Widget _deptPanel(Neo n) {
    Widget field(Widget w, [double width = 220]) => SizedBox(width: width, child: w);
    return AdminPanel(
      'Phòng ban và kênh',
      note: 'Mỗi phòng ban mới có sẵn kênh #thông-báo, #chung và phòng thoại "phòng-họp". Ảnh và biểu tượng phòng ban sửa ở Cài đặt công ty. Mọi người thấy kênh của phòng mình và kênh toàn công ty; người trong Ban lãnh đạo thấy tất cả. Quyền quản trị chỉ để quản lý tài khoản, không tự mở được kênh phòng khác.',
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(onPressed: () => s.go('company'), icon: const Icon(Icons.settings_outlined, size: 18), label: const Text('Mở Cài đặt công ty')),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            field(
              TextField(
                controller: _dName,
                decoration: const InputDecoration(labelText: 'Phòng ban mới', hintText: 'Ví dụ: Kỹ thuật'),
                onSubmitted: (_) => _createDept(),
              ),
            ),
            field(
              DropdownButtonFormField<String>(
                initialValue: _dKind,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Loại'),
                items: const [
                  DropdownMenuItem(value: 'normal', child: Text('Phòng ban')),
                  DropdownMenuItem(value: 'leadership', child: Text('Ban lãnh đạo')),
                ],
                onChanged: (v) => _dKind = v ?? 'normal',
              ),
              180,
            ),
            FilledButton(onPressed: _createDept, child: const Text('Tạo phòng ban')),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            field(
              TextField(
                controller: _cName,
                decoration: const InputDecoration(labelText: 'Kênh mới', hintText: 'Ví dụ: dự-án-a'),
              ),
            ),
            field(
              DropdownButtonFormField<String>(
                initialValue: _cKind,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Loại kênh'),
                items: const [
                  DropdownMenuItem(value: 'text', child: Text('Kênh chat')),
                  DropdownMenuItem(value: 'voice', child: Text('Phòng thoại (ai cũng nói)')),
                  DropdownMenuItem(value: 'meeting', child: Text('Phòng họp (có chủ trì, giơ tay)')),
                ],
                onChanged: (v) => _cKind = v ?? 'text',
              ),
            ),
            field(
              DropdownButtonFormField<int?>(
                initialValue: s.departments.any((d) => d['id'] == _cDept) ? _cDept : null,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Thuộc'),
                items: [
                  const DropdownMenuItem<int?>(value: null, child: Text('Toàn công ty')),
                  for (final d in s.departments)
                    DropdownMenuItem<int?>(
                      value: d['id'] as int,
                      child: Text('${d['name']}', overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => _cDept = v,
              ),
            ),
            field(
              TextField(
                controller: _cTopic,
                decoration: const InputDecoration(labelText: 'Mô tả'),
                onSubmitted: (_) => _createChannel(),
              ),
            ),
            OutlinedButton(onPressed: _createChannel, child: const Text('Tạo kênh')),
          ],
        ),
        const SizedBox(height: 14),
        Text(s.departments.map((d) => '${d['name']}${d['kind'] == 'leadership' ? ' (Ban lãnh đạo)' : ''}').join(' · '), style: TextStyle(color: n.faint)),
      ],
    );
  }

  Widget _auditPanel(Neo n) => AdminPanel(
    'Nhật ký hoạt động',
    children: [
      if (_audit.isEmpty) Text('Chưa có hoạt động nào.', style: TextStyle(color: n.mut)),
      _RTable(
        cols: const [('Lúc', 2), ('Người', 2), ('Việc', 2), ('Chi tiết', 4)],
        rows: [
          for (final a in _audit)
            [
              Text(_when(a['at'] as int), style: const TextStyle(fontWeight: FontWeight.w600)),
              Text('${a['user'] ?? '—'}'),
              Text(_act[a['action']] ?? '${a['action']}'),
              Text('${a['detail'] ?? ''}', style: TextStyle(color: n.mut)),
            ],
        ],
      ),
    ],
  );
}

/// Bảng .rtable của web: rộng thì là bảng cột co giãn; hẹp thì thành thẻ có nhãn từng ô (không cuộn ngang).
/// Cột nhãn rỗng (nút) nằm cuối thẻ.
class _RTable extends StatelessWidget {
  const _RTable({required this.cols, required this.rows, this.minWide = 760});
  final List<(String, int)> cols;
  final List<List<Widget>> rows;
  final double minWide;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth >= minWide) {
          Widget line(List<Widget> cells) => Container(
            padding: const EdgeInsets.symmetric(vertical: 9),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: n.line)),
            ),
            child: Row(
              children: [
                for (var i = 0; i < cols.length; i++)
                  Expanded(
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
                  Text(
                    h.$1,
                    style: TextStyle(color: n.mut, fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
              ]),
              for (final r in rows) line(r),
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
                  color: n.card2.withValues(alpha: .5),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: n.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    r.first,
                    const SizedBox(height: 6),
                    for (var i = 1; i < r.length; i++)
                      if (cols[i].$1.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 100,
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
                          padding: const EdgeInsets.only(top: 8),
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

// ---------------------------------------------------------------- Nhóm riêng tư (cột kênh của Chat)

const teamIcons = ['users', 'star', 'rocket', 'bolt', 'lock', 'chart', 'briefcase', 'heart', 'code', 'flag'];
const teamColors = ['#7C5CFF', '#2F6BFF', '#14A38B', '#1F9D55', '#E0884F', '#E5484D', '#D6409F', '#64748B'];

List<Map<String, dynamic>> teamsOf(Store s) => ((s.boot['teams'] ?? []) as List).map((t) => (t as Map).cast<String, dynamic>()).toList();
bool canEmergencyOf(Store s) => s.boot['canEmergency'] == true;

/// Biểu tượng nhóm trên nền màu nhóm (teamIcon của web).
class TeamIcon extends StatelessWidget {
  const TeamIcon(this.t, {super.key, this.size = 18});
  final Map t;
  final double size;
  @override
  Widget build(BuildContext context) {
    final col = hexColor(t['color']);
    return Container(
      width: size + 8,
      height: size + 8,
      decoration: BoxDecoration(color: col.withValues(alpha: .18), borderRadius: BorderRadius.circular((size + 8) * .3)),
      child: Icon(webIcon(t['icon'] as String? ?? 'users'), size: size - 2, color: col),
    );
  }
}

/// Tạo nhóm (teamId null) hoặc mở cài đặt nhóm (thành viên, truy cập khẩn cấp, sửa, xoá, rời).
/// Gắn vào nút "+" và bánh răng của mục "Nhóm riêng tư" trong cột kênh.
Future<void> showTeamDialog(BuildContext context, Store store, {int? teamId}) => showDialog(context: context, builder: (_) => teamId == null ? _TeamForm(store, null) : _TeamSettings(store, teamId));

/// Danh sách mọi nhóm riêng tư trong công ty, để mở truy cập khẩn cấp (chỉ khi boot.canEmergency: quản trị viên / Chủ tịch).
Future<void> showAllTeamsDialog(BuildContext context, Store store) async {
  try {
    final r = await store.api.get('/api/admin/teams') as Map;
    if (!context.mounted) return;
    await showDialog(context: context, builder: (_) => _AllTeams(store, (r['teams'] as List).map((t) => (t as Map).cast<String, dynamic>()).toList()));
  } on ApiError catch (e) {
    if (context.mounted) adminToast(context, e.message, 6000);
  }
}

/// Mở kênh chat của nhóm.
Future<void> _openTeamChat(Store s, int teamId, [int? channelId]) async {
  final ch = channelId ?? s.channels.where((c) => c.teamId == teamId && !c.isVoice).firstOrNull?.id;
  s.go('chat');
  if (ch != null) {
    s.messages.remove('c:$ch');
    await s.open('c:$ch');
  }
}

class _DialogShell extends StatelessWidget {
  const _DialogShell({required this.title, required this.children, this.actions = const []});
  final Widget title;
  final List<Widget> children;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.all(16),
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: DefaultTextStyle.merge(
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    child: title,
                  ),
                ),
                IconButton(tooltip: 'Đóng', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
              ],
            ),
            const SizedBox(height: 8),
            Flexible(
              child: SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
              ),
            ),
            if (actions.isNotEmpty) ...[const SizedBox(height: 14), Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: actions)],
          ],
        ),
      ),
    ),
  );
}

/// Chọn nhiều người (userPicker của web).
class _UserPicker extends StatefulWidget {
  const _UserPicker(this.store, this.chosen, {this.exclude = const []});
  final Store store;
  final Set<int> chosen;
  final List<int> exclude;
  @override
  State<_UserPicker> createState() => _UserPickerState();
}

class _UserPickerState extends State<_UserPicker> {
  String _q = '';
  @override
  Widget build(BuildContext context) {
    final s = widget.store, n = context.neo;
    String dept(User u) => s.departments.where((d) => d['id'] == u.deptId).firstOrNull?['name'] as String? ?? '';
    final k = foldVi(_q);
    final list = s.users.values.where((u) => u.id != s.myId && !u.bot && !widget.exclude.contains(u.id) && (k.isEmpty || foldVi(u.name).contains(k) || foldVi(dept(u)).contains(k))).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          decoration: const InputDecoration(hintText: 'Tìm theo tên hoặc phòng ban', prefixIcon: Icon(Icons.search), isDense: true),
          onChanged: (v) => setState(() => _q = v),
        ),
        const SizedBox(height: 6),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 260),
          child: list.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text('Không tìm thấy ai.', style: TextStyle(color: n.mut)),
                )
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final u in list)
                      CheckboxListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                        value: widget.chosen.contains(u.id),
                        onChanged: (v) => setState(() => v == true ? widget.chosen.add(u.id) : widget.chosen.remove(u.id)),
                        secondary: Avatar(s, u, size: 28, online: s.online.contains(u.id)),
                        title: Text(u.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text('${positions[u.position] ?? ''} · ${dept(u)}', style: TextStyle(color: n.mut, fontSize: 12)),
                      ),
                  ],
                ),
        ),
        Text(widget.chosen.isEmpty ? 'Chưa chọn ai' : 'Đã chọn ${widget.chosen.length} người', style: TextStyle(color: n.mut, fontSize: 12.5)),
      ],
    );
  }
}

class _TeamForm extends StatefulWidget {
  const _TeamForm(this.store, this.team);
  final Store store;
  final Map<String, dynamic>? team;
  @override
  State<_TeamForm> createState() => _TeamFormState();
}

class _TeamFormState extends State<_TeamForm> {
  Store get s => widget.store;
  late final _name = TextEditingController(text: widget.team?['name'] as String? ?? '');
  late final _desc = TextEditingController(text: widget.team?['description'] as String? ?? '');
  late String _icon = widget.team?['icon'] as String? ?? 'rocket';
  late String _color = widget.team?['color'] as String? ?? teamColors.first;
  final _chosen = <int>{};
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_name.text.trim().isEmpty) return adminToast(context, 'Nhập tên nhóm');
    setState(() => _busy = true);
    final body = {'name': _name.text, 'description': _desc.text, 'icon': _icon, 'color': _color};
    try {
      final t = widget.team;
      if (t != null) {
        await s.api.post('/api/teams/${t['id']}', body);
        if (mounted) {
          adminToast(context, 'Đã lưu nhóm');
          Navigator.pop(context);
        }
        return;
      }
      final r = await s.api.post('/api/teams', {...body, 'members': _chosen.toList()}) as Map;
      await s.loadBootstrap();
      if (!mounted) return;
      adminToast(context, 'Đã tạo nhóm ${(r['team'] as Map)['name']}');
      Navigator.pop(context);
      await _openTeamChat(s, (r['team'] as Map)['id'] as int, r['channelId'] as int?);
    } on ApiError catch (e) {
      if (mounted) {
        adminToast(context, e.message, 6000);
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final edit = widget.team != null;
    return _DialogShell(
      title: Row(
        children: [
          Icon(edit ? Icons.edit_outlined : Icons.lock_outline, size: 18),
          const SizedBox(width: 8),
          Flexible(child: Text(edit ? 'Sửa nhóm' : 'Tạo nhóm riêng tư')),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
        FilledButton(onPressed: _busy ? null : _submit, child: Text(edit ? 'Lưu' : 'Tạo nhóm')),
      ],
      children: [
        ListenableBuilder(
          listenable: _name,
          builder: (_, _) => Row(
            children: [
              TeamIcon({'icon': _icon, 'color': _color}, size: 30),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _name.text.isEmpty ? 'Tên nhóm' : _name.text,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _name,
          autofocus: true,
          maxLength: 50,
          decoration: const InputDecoration(labelText: 'Tên nhóm', hintText: 'Ví dụ: Dự án Sao Mai', counterText: ''),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _desc,
          maxLength: 200,
          decoration: const InputDecoration(labelText: 'Mô tả', hintText: 'Nhóm làm gì? (không bắt buộc)', counterText: ''),
        ),
        const SizedBox(height: 12),
        Text('Biểu tượng', style: TextStyle(color: n.mut, fontSize: 13)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final k in teamIcons)
              IconButton(
                tooltip: k,
                isSelected: k == _icon,
                style: IconButton.styleFrom(
                  backgroundColor: k == _icon ? n.acc.withValues(alpha: .16) : n.card2,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () => setState(() => _icon = k),
                icon: Icon(webIcon(k), size: 18, color: k == _icon ? n.acct : n.mut),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text('Màu', style: TextStyle(color: n.mut, fontSize: 13)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [for (final c in teamColors) Swatch(hexColor(c), on: c == _color, label: 'Màu $c', onTap: () => setState(() => _color = c))],
        ),
        if (!edit) ...[const SizedBox(height: 14), Text('Mời thành viên', style: TextStyle(color: n.mut, fontSize: 13)), const SizedBox(height: 6), _UserPicker(s, _chosen)],
        const SizedBox(height: 12),
        Text('Chỉ thành viên nhóm xem được tin nhắn, phòng thoại và kho file của nhóm. Ban lãnh đạo cũng không tự xem được.', style: TextStyle(color: n.mut, fontSize: 13)),
      ],
    );
  }
}

class _TeamSettings extends StatefulWidget {
  const _TeamSettings(this.store, this.teamId);
  final Store store;
  final int teamId;
  @override
  State<_TeamSettings> createState() => _TeamSettingsState();
}

class _TeamSettingsState extends State<_TeamSettings> {
  Store get s => widget.store;
  List<Map<String, dynamic>> _log = [];
  String? _sure; // nút đang chờ bấm lần hai, vd. "kick:12"

  @override
  void initState() {
    super.initState();
    _loadLog();
  }

  Future<void> _loadLog() async {
    try {
      final r = await s.api.get('/api/teams/${widget.teamId}/emergency') as Map;
      _log = (r['log'] as List).map((e) => (e as Map).cast<String, dynamic>()).toList();
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> _do(Future<dynamic> Function() f, String ok, {bool close = false}) async {
    try {
      await f();
      if (!mounted) return;
      adminToast(context, ok);
      if (close) Navigator.pop(context);
      _sure = null;
      _loadLog();
    } on ApiError catch (e) {
      if (mounted) adminToast(context, e.message, 6000);
    }
  }

  /// Hỏi lại bằng cách bấm lần hai (giống web).
  bool _twice(String key) {
    if (_sure == key) return true;
    setState(() => _sure = key);
    return false;
  }

  Future<void> _delete(Map t) async {
    final v = await _askText(
      context,
      'Xoá nhóm ${t['name']}',
      'Gõ "${t['name']}" để xác nhận',
      note: 'Toàn bộ tin nhắn, phòng thoại và kho file của nhóm sẽ bị xoá vĩnh viễn, không khôi phục được.',
      ok: 'Xoá vĩnh viễn',
      danger: true,
    );
    if (v == null) return;
    await _do(() => s.api.post('/api/teams/${t['id']}/delete', {'confirm': v.$1}), 'Đã xoá nhóm', close: true);
  }

  Future<void> _add(Map t) async {
    final chosen = <int>{};
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => _DialogShell(
        title: Text('Thêm người vào ${t['name']}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Thêm')),
        ],
        children: [_UserPicker(s, chosen, exclude: (t['members'] as List).cast<int>())],
      ),
    );
    if (ok != true) return;
    if (chosen.isEmpty) return mounted ? adminToast(context, 'Chọn ít nhất một người') : null;
    await _do(() => s.api.post('/api/teams/${t['id']}/members', {'add': chosen.toList()}), 'Đã thêm ${chosen.length} người');
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final t = teamsOf(s).where((x) => x['id'] == widget.teamId).firstOrNull;
        if (t == null) {
          return _DialogShell(
            title: const Text('Nhóm riêng tư'),
            children: [Text('Nhóm không còn hoặc bạn không còn trong nhóm.', style: TextStyle(color: n.mut))],
          );
        }
        final owner = t['role'] == 'owner';
        final em = t['emergency'] as Map?;
        final members = (t['members'] as List).cast<int>();
        String dept(User u) => s.departments.where((d) => d['id'] == u.deptId).firstOrNull?['name'] as String? ?? '';
        return _DialogShell(
          title: Row(
            children: [
              TeamIcon(t),
              const SizedBox(width: 8),
              Flexible(child: Text('${t['name']}', overflow: TextOverflow.ellipsis)),
            ],
          ),
          actions: [
            if (owner) ...[
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: n.bad),
                onPressed: () => _delete(t),
                icon: const Icon(Icons.delete_outline, size: 16),
                label: const Text('Xoá nhóm'),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  showDialog(context: context, builder: (_) => _TeamForm(s, t));
                },
                icon: const Icon(Icons.edit_outlined, size: 16),
                label: const Text('Sửa thông tin'),
              ),
            ],
            if (t['role'] != null)
              OutlinedButton.icon(
                onPressed: () async {
                  if (!_twice('leave')) return;
                  try {
                    final r = await s.api.post('/api/teams/${t['id']}/leave') as Map;
                    if (!context.mounted) return;
                    adminToast(context, r['deleted'] == true ? 'Bạn là người cuối cùng nên nhóm đã được xoá' : 'Đã rời nhóm ${t['name']}');
                    Navigator.pop(context);
                  } on ApiError catch (e) {
                    if (context.mounted) adminToast(context, e.message, 6000);
                  }
                },
                icon: const Icon(Icons.logout, size: 16),
                label: Text(_sure == 'leave' ? 'Bấm lần nữa để rời' : 'Rời nhóm'),
              ),
          ],
          children: [
            if ('${t['description'] ?? ''}'.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text('${t['description']}', style: TextStyle(color: n.mut)),
              ),
            if (t['readOnly'] == true && em != null)
              _EmBanner(
                text: 'Bạn đang xem nhóm này bằng truy cập khẩn cấp (chỉ đọc) đến ${_when(em['until'] as int)}.',
                action: OutlinedButton(onPressed: () => _do(() => s.api.post('/api/emergency/${em['id']}/end'), 'Đã kết thúc truy cập khẩn cấp', close: true), child: const Text('Kết thúc ngay')),
              ),
            Row(
              children: [
                Expanded(
                  child: Text('Thành viên · ${members.length}', style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                if (owner) TextButton.icon(onPressed: () => _add(t), icon: const Icon(Icons.add, size: 16), label: const Text('Thêm người')),
              ],
            ),
            for (final uid in members)
              () {
                final u = s.userById(uid);
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      Avatar(s, u, size: 32, online: s.online.contains(uid)),
                      ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 140, maxWidth: 220),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              u.name,
                              style: const TextStyle(fontWeight: FontWeight.w700),
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              '${positions[u.position] ?? ''} · ${dept(u)}',
                              style: TextStyle(color: n.mut, fontSize: 12),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      if (uid == t['ownerId'])
                        Chip(avatar: const Icon(Icons.star_outline, size: 14), label: const Text('Trưởng nhóm'), visualDensity: VisualDensity.compact)
                      else if (owner) ...[
                        OutlinedButton(
                          onPressed: () {
                            if (_twice('owner:$uid')) _do(() => s.api.post('/api/teams/${t['id']}/owner', {'userId': uid}), '${u.name} giờ là trưởng nhóm', close: true);
                          },
                          child: Text(_sure == 'owner:$uid' ? 'Xác nhận giao?' : 'Giao trưởng nhóm'),
                        ),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(foregroundColor: n.bad),
                          onPressed: () {
                            if (!_twice('kick:$uid')) return;
                            _do(
                              () => s.api.post('/api/teams/${t['id']}/members', {
                                'remove': [uid],
                              }),
                              'Đã mời ${u.name} ra khỏi nhóm',
                            );
                          },
                          child: Text(_sure == 'kick:$uid' ? 'Bấm lần nữa' : 'Mời ra'),
                        ),
                      ],
                    ],
                  ),
                );
              }(),
            const SizedBox(height: 12),
            const Text('Lịch sử truy cập khẩn cấp', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            if (_log.isEmpty) Text('Chưa ai dùng truy cập khẩn cấp với nhóm này.', style: TextStyle(color: n.mut, fontSize: 13)),
            for (final e in _log)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(e['active'] == true ? Icons.visibility_outlined : Icons.schedule, size: 18, color: e['active'] == true ? n.bad : n.mut),
                title: Text(
                  '${e['name']} · ${_when(e['at'] as int)}${e['active'] == true
                      ? ' · đang xem đến ${hhmm(DateTime.fromMillisecondsSinceEpoch(e['until'] as int))}'
                      : e['endedAt'] != null
                      ? ' · đã kết thúc'
                      : ' · đã hết hạn'}',
                ),
                subtitle: Text('Lý do: ${e['reason']}'),
                trailing: e['active'] == true && canEmergencyOf(s)
                    ? OutlinedButton(onPressed: () => _do(() => s.api.post('/api/emergency/${e['id']}/end'), 'Đã kết thúc truy cập khẩn cấp', close: true), child: const Text('Kết thúc'))
                    : null,
              ),
          ],
        );
      },
    );
  }
}

class _EmBanner extends StatelessWidget {
  const _EmBanner({required this.text, required this.action});
  final String text;
  final Widget action;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: n.bad.withValues(alpha: .1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: n.bad.withValues(alpha: .4)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(Icons.visibility_outlined, size: 16, color: n.bad),
          Text(text),
          action,
        ],
      ),
    );
  }
}

class _AllTeams extends StatelessWidget {
  const _AllTeams(this.store, this.teams);
  final Store store;
  final List<Map<String, dynamic>> teams;

  Future<void> _emergency(BuildContext context, Map t) async {
    final v = await _askText(
      context,
      'Truy cập khẩn cấp: ${t['name']}',
      'Lý do (cả nhóm sẽ thấy)',
      note: 'Bạn sẽ chỉ đọc được tin nhắn và kho file của nhóm trong thời gian chọn. Mọi thành viên nhận thông báo ngay, kèm tên bạn và lý do. Lần mở được ghi vào nhật ký quản trị.',
      ok: 'Mở truy cập',
      danger: true,
      area: true,
      hours: true,
    );
    if (v == null) return;
    try {
      final r = await store.api.post('/api/teams/${t['id']}/emergency', {'reason': v.$1, 'hours': v.$2}) as Map;
      await store.loadBootstrap();
      if (!context.mounted) return;
      Navigator.pop(context);
      adminToast(context, 'Đã mở truy cập khẩn cấp (chỉ đọc)');
      await _openTeamChat(store, t['id'] as int, r['channelId'] as int?);
    } on ApiError catch (e) {
      if (context.mounted) adminToast(context, e.message, 6000);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    String day(int ms) {
      final d = DateTime.fromMillisecondsSinceEpoch(ms);
      return '${d.day}/${d.month}/${d.year}';
    }

    return _DialogShell(
      title: Row(
        children: [
          const Icon(Icons.shield_outlined, size: 18),
          const SizedBox(width: 8),
          Flexible(child: Text('Nhóm riêng tư trong ${store.company['name'] ?? ''}', overflow: TextOverflow.ellipsis)),
        ],
      ),
      children: [
        Text(
          'Bạn thấy tên và số người của mỗi nhóm, không thấy nội dung. Khi thật sự cần (khiếu nại, điều tra, nhân sự nghỉ đột xuất…), mở truy cập khẩn cấp: chỉ đọc, có thời hạn, cả nhóm được báo ngay kèm lý do và lưu vào nhật ký.',
          style: TextStyle(color: n.mut, fontSize: 13),
        ),
        const SizedBox(height: 10),
        if (teams.isEmpty) Text('Công ty chưa có nhóm riêng tư nào.', style: TextStyle(color: n.mut)),
        for (final t in teams)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                TeamIcon(t),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 300),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${t['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(
                        'Trưởng nhóm ${t['ownerName']} · ${t['memberCount']} người · tạo ${day(t['createdAt'] as int)}${t['lastEmergency'] != null ? ' · lần khẩn cấp gần nhất ${day(t['lastEmergency'] as int)}' : ''}',
                        style: TextStyle(color: n.mut, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                if (t['isMember'] == true)
                  OutlinedButton(
                    onPressed: () {
                      Navigator.pop(context);
                      _openTeamChat(store, t['id'] as int);
                    },
                    child: const Text('Mở nhóm'),
                  )
                else if (t['emergency'] != null) ...[
                  Text('đang xem đến ${hhmm(DateTime.fromMillisecondsSinceEpoch((t['emergency'] as Map)['until'] as int))}', style: TextStyle(color: n.bad, fontSize: 12.5)),
                  OutlinedButton(
                    onPressed: () {
                      Navigator.pop(context);
                      _openTeamChat(store, t['id'] as int);
                    },
                    child: const Text('Mở'),
                  ),
                ] else
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: n.bad),
                    onPressed: () => _emergency(context, t),
                    icon: const Icon(Icons.warning_amber_outlined, size: 16),
                    label: const Text('Truy cập khẩn cấp'),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Hộp hỏi một dòng chữ (askText của web). Trả về (chữ, số giờ) hoặc null khi huỷ.
Future<(String, int)?> _askText(BuildContext context, String title, String label, {String? note, String ok = 'Lưu', bool danger = false, bool area = false, bool hours = false}) {
  final c = TextEditingController();
  var h = 24;
  return showDialog<(String, int)>(
    context: context,
    builder: (ctx) {
      final n = ctx.neo;
      void done() {
        if (c.text.trim().isNotEmpty) Navigator.pop(ctx, (c.text.trim(), h));
      }

      return _DialogShell(
        title: Text(title),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Huỷ')),
          FilledButton(
            style: danger ? FilledButton.styleFrom(backgroundColor: n.bad) : null,
            onPressed: done,
            child: Text(ok),
          ),
        ],
        children: [
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(note, style: TextStyle(color: n.mut)),
            ),
          TextField(
            controller: c,
            autofocus: true,
            minLines: area ? 3 : 1,
            maxLines: area ? 5 : 1,
            maxLength: 300,
            decoration: InputDecoration(labelText: label, counterText: ''),
            onSubmitted: area ? null : (_) => done(),
          ),
          if (hours) ...[
            const SizedBox(height: 10),
            DropdownButtonFormField<int>(
              initialValue: h,
              decoration: const InputDecoration(labelText: 'Thời hạn'),
              items: const [
                DropdownMenuItem(value: 1, child: Text('1 giờ')),
                DropdownMenuItem(value: 4, child: Text('4 giờ')),
                DropdownMenuItem(value: 24, child: Text('24 giờ')),
                DropdownMenuItem(value: 72, child: Text('3 ngày')),
              ],
              onChanged: (v) => h = v ?? 24,
            ),
          ],
        ],
      );
    },
  ); // shortcut: không dispose c (hộp còn chạy hiệu ứng đóng); bộ nhớ nhỏ, GC tự thu
}
