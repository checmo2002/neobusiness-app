import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart';
import 'company_settings.dart';
import 'daily_kit.dart' show Btn, BtnKind, Fl, ModalBody, WChip, WSearch, flInput, formActions, isPhone, mix, pagePad, showWebModal;
import 'icons.dart';
import 'jobs.dart' show HrChip, HrHeader, HrSelect, HrTable, hrCheck, hrField, hrInput, hrInputText;

const leadPositions = ['chu_tich', 'pho_chu_tich', 'tong_giam_doc', 'pho_tong_giam_doc', 'thanh_vien_bld'];
const deptPositions = ['truong_phong', 'pho_phong', 'truong_nhom', 'nhan_vien'];

/// Mã việc trong nhật ký (audit(...) của server.js) → chữ tiếng Việt. Thiếu mã thì hiện nguyên mã.
const auditActions = {
  'setup': 'Thiết lập công ty',
  'company-signup': 'Đăng ký công ty',
  'personal-signup': 'Đăng ký tài khoản cá nhân',
  'company-create': 'Tạo công ty',
  'company-profile': 'Sửa hồ sơ công ty',
  'login': 'Đăng nhập',
  'login-password-ok': 'Đúng mật khẩu, chờ mã 2 lớp',
  'login-qr': 'Đăng nhập bằng QR',
  'forgot-sent': 'Gửi mail quên mật khẩu',
  'password-change': 'Đổi mật khẩu',
  'password-reset': 'Đặt lại mật khẩu',
  '2fa-on': 'Bật xác thực 2 lớp',
  '2fa-off': 'Tắt xác thực 2 lớp',
  'account-deleted': 'Xoá tài khoản',
  'data-export': 'Tải dữ liệu cá nhân',
  'profile-edit': 'Sửa hồ sơ',
  'dept-create': 'Tạo phòng ban',
  'dept-profile': 'Sửa giao diện phòng ban',
  'channel-create': 'Tạo kênh',
  'user-create': 'Cấp tài khoản',
  'user-reset': 'Cấp lại mật khẩu',
  'user-reset-mail': 'Gửi mail đặt lại mật khẩu',
  'user-update': 'Sửa tài khoản',
  'user-attach': 'Thêm tài khoản dùng chung',
  'invite-create': 'Tạo link mời',
  'invite-sent': 'Gửi lời mời',
  'invite-accepted': 'Nhận lời mời',
  'join-approve': 'Duyệt vào công ty',
  'request-approve': 'Duyệt đơn',
  'request-reject': 'Từ chối đơn',
  'att-edit': 'Sửa chấm công',
  'att-settings': 'Cài đặt chấm công',
  'shift-save': 'Lưu ca làm',
  'shift-delete': 'Xoá ca làm',
  'salary-set': 'Đặt lương',
  'points': 'Cộng / trừ điểm',
  'contract-create': 'Tạo hợp đồng',
  'contract-update': 'Sửa hợp đồng',
  'cash-import': 'Nhập sổ thu chi',
  'cash-undo': 'Huỷ lần nhập thu chi',
  'drive-file-delete': 'Xoá tệp',
  'drive-folder-delete': 'Xoá thư mục',
  'job-post': 'Đăng tin tuyển dụng',
  'team-create': 'Tạo nhóm',
  'team-delete': 'Xoá nhóm',
  'team-emergency': 'Truy cập khẩn cấp nhóm',
  'neox-conf': 'Cài đặt Neox',
  'ai-bot': 'Trợ lý AI',
  'ai-connect': 'Kết nối Claude',
  'ai-revoke': 'Ngắt kết nối Claude',
  'ai-message': 'Neox đăng tin',
  'ai-project': 'Neox tạo dự án',
  'ai-task': 'Neox giao việc',
  'ai-task-edit': 'Neox sửa việc',
  'plan-change': 'Đổi gói',
  'plan-expired': 'Gói hết hạn',
  'order-create': 'Tạo đơn thanh toán',
  'order-paid': 'Đã thanh toán',
  'verify-request': 'Gửi yêu cầu xác minh',
  'verify-approve': 'Được xác minh',
  'verify-reject': 'Bị từ chối xác minh',
  'verify-revoke': 'Bị thu hồi tích',
  'platform-setup': 'Thiết lập nền tảng',
  'platform-settings': 'Cài đặt nền tảng',
  'platform-transfer': 'Chuyển quyền nền tảng',
  'demo-start': 'Mở bản dùng thử',
};

/// Chi tiết nhật ký: đổi mã chức vụ (thanh_vien_bld, truong_phong…) thành tên chức vụ.
String auditDetail(Object? d) => '${d ?? ''}'.replaceAllMapped(RegExp(r'\b[a-z]+(?:_[a-z]+)+\b'), (m) => positions[m[0]] ?? m[0]!);

const _roles = [
  ('Nhân viên', 'Chat, Lịch, Công việc, Chấm công và đơn từ, Kho file. Hợp đồng nếu phòng được bật.'),
  ('Trưởng nhóm', 'Như nhân viên, thêm: giao việc cho người trong phòng, lên lịch và kế hoạch của phòng.'),
  ('Trưởng, phó phòng', 'Như trưởng nhóm, thêm: duyệt đơn và xem bảng công của phòng, xem hợp đồng của phòng, sửa kênh và giao diện phòng.'),
  ('Nhân sự (tích "Nhân sự")', 'Thêm: bảng công cả công ty, sửa công, duyệt mọi đơn, cài đặt chấm công, màn hình mã QR.'),
  ('Ban lãnh đạo', 'Không chấm công. Thấy mọi phòng ban, Bảng công, duyệt đơn, Hợp đồng của cả công ty, Dashboard Chủ tịch (gói Cao cấp).'),
  ('Quản trị viên', 'Thêm: Quản trị công ty (tài khoản, phòng ban, phân quyền), Gói và xác minh, thanh toán.'),
];

String _when(int ms) => fmtWhen(DateTime.fromMillisecondsSinceEpoch(ms));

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
  String _auditWho = '', _auditAct = ''; // lọc nhật ký: theo người, theo loại việc ('' = tất cả)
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
    final head = HrHeader(null, 'Quản trị', 'Phòng ban, kênh, tài khoản nhân viên và nhật ký', pad: 24, store: s);
    if (!_admin) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          head,
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  NeoIcon('shield', size: 44, color: n.faint),
                  const SizedBox(height: 10),
                  Text('Chỉ quản trị viên công ty mở được trang này.', style: TextStyle(color: n.mut)),
                  const SizedBox(height: 10),
                  Btn('Về Chat', onTap: () => s.go('chat')),
                ],
              ),
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        head,
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: pagePad(context),
              children: [
                pageCols(
                  tall: _neoxPanel(n),
                  side: [_rolesPanel(n), _joinPanel(n)],
                  wide: [
                    if (_err != null) Text(_err!, style: TextStyle(color: n.bad, fontSize: 14, fontWeight: FontWeight.w600)),
                    if (_users == null && _err == null) Text('Đang tải…', style: TextStyle(color: n.mut)),
                    if (_users != null) ...[_membersPanel(n), _deptPanel(n), _auditPanel(n)],
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _neoxPanel(Neo n) {
    final hours = [-1, 6, 7, 8, 9, 10];
    const b = TextStyle(fontWeight: FontWeight.w700);
    return AdminPanel(
      'Neox · trợ lý điều hành AI',
      icon: 'sparkle',
      noteWidget: Text.rich(
        const TextSpan(
          children: [
            TextSpan(text: 'Neox là người quản lý công việc của công ty, không nhận tin nhắn. Ban lãnh đạo ra lệnh cho Neox qua Claude (claude.ai → Connectors, xem '),
            TextSpan(text: 'Cài đặt → Neox trên Claude', style: b),
            TextSpan(text: '): Claude đọc sổ tay quy trình dưới đây, chia việc, giao đúng người dưới tên Neox và báo tiến độ cho bạn. Trên app, Neox tự tóm tắt buổi sáng và nhắc việc.'),
          ],
        ),
        style: TextStyle(color: n.mut),
      ),
      children: _neox == null
          ? [Text(_neoxErr ?? 'Đang tải…', style: TextStyle(color: _neoxErr != null ? n.bad : n.mut))]
          : [
              Fl(
                'Sổ tay quy trình của công ty (Neox đọc cái này để chia việc: loại dự án, hạng mục, số ngày, ai làm)',
                TextField(
                  controller: _playbook,
                  minLines: 14,
                  maxLines: 14,
                  maxLength: 20000,
                  style: TextStyle(fontSize: 15, color: n.tx, height: 1.3),
                  decoration: flInput(context).copyWith(counterText: '', contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10)),
                ),
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, c) {
                  final sel = Fl(
                    'Tóm tắt buổi sáng vào #toàn-công-ty',
                    HrSelect('$_brief', {for (final h in hours) '$h': h < 0 ? 'Không gửi' : '$h:00 (thứ 2 – thứ 7)'}, (v) => setState(() => _brief = int.parse(v)), height: 42, fontSize: 15, padLeft: 12),
                  );
                  final chk = Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(padding: const EdgeInsets.only(top: 2), child: hrCheck(context, _remind, (v) => setState(() => _remind = v))),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text('Nhắn riêng nhắc việc sắp tới hạn (trước 24 giờ) và việc đã trễ', style: TextStyle(fontSize: 14, height: 1.5, color: n.tx)),
                      ),
                    ],
                  );
                  if (c.maxWidth < 412) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [sel, const SizedBox(height: 12), chk]);
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(child: sel),
                      const SizedBox(width: 12),
                      Expanded(child: Padding(padding: const EdgeInsets.only(bottom: 8), child: chk)),
                    ],
                  );
                },
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  Btn('Lưu', kind: BtnKind.primary, onTap: _saveNeox),
                  Btn(
                    'Dùng lại quy trình mẫu',
                    onTap: () {
                      _playbook.text = '${_neox!['defaultPlaybook'] ?? ''}';
                      adminToast(context, 'Đã điền quy trình mẫu, bấm Lưu để giữ');
                    },
                  ),
                ],
              ),
            ],
    );
  }

  Widget _rolesPanel(Neo n) {
    final phone = isPhone(context);
    return AdminPanel(
      'Ai thấy gì',
      note: 'Mục ở cột trái tự đổi theo chức vụ và quyền của từng người.',
      children: [
        Container(
          decoration: BoxDecoration(border: Border.all(color: n.line), borderRadius: BorderRadius.circular(12)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, (r, t)) in _roles.indexed)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(border: i > 0 ? Border(top: BorderSide(color: n.line)) : null),
                  child: phone
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(r, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: n.tx)),
                            const SizedBox(height: 2),
                            Text(t, style: TextStyle(fontSize: 14, color: n.mut)),
                          ],
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(width: 210, child: Text(r, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: n.tx))),
                            const SizedBox(width: 14),
                            Expanded(child: Text(t, style: TextStyle(fontSize: 14, color: n.mut))),
                          ],
                        ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text.rich(
          const TextSpan(
            children: [
              TextSpan(text: 'Bật / tắt Hợp đồng cho từng phòng: ở danh sách kênh, chọn phòng ở nút '),
              TextSpan(text: 'Phòng ban', style: TextStyle(fontWeight: FontWeight.w700)),
              TextSpan(text: ' rồi bấm bánh răng cạnh tên phòng.'),
            ],
          ),
          style: TextStyle(color: n.mut, fontSize: 13),
        ),
      ],
    );
  }

  Widget _joinPanel(Neo n) => AdminPanel(
    'Thêm người vào công ty',
    note: 'Mỗi người tự đăng ký tài khoản NeoBusiness của mình. Nhân sự gửi link hoặc mã QR mời, người đó bấm vào để xin vào, rồi Nhân sự duyệt và xếp phòng ban. Gói ${s.company['planName'] ?? ''}.',
    children: [
      Align(
        alignment: Alignment.centerLeft,
        child: Btn('Mở Nhân sự → Link mời', kind: BtnKind.primary, icon: 'link', onTap: () => s.go('people')),
      ),
    ],
  );

  Widget _membersPanel(Neo n) {
    final users = _users!;
    Widget sel(String v, Map<String, String> o, ValueChanged<String> f) => HrSelect(v, o, f, height: 34, fontSize: 15, radius: 8, padLeft: 12);
    return AdminPanel(
      'Thành viên (${users.where((u) => u['kind'] != 'ai').length})', // không tính Neox (trợ lý AI)
      children: [
        if (_tempPw != null) _tempBox(n),
        HrTable(
          const ['Người dùng', 'Phòng ban', 'Chức vụ', 'Quản trị', 'Nhân sự', 'Bảo mật', ''],
          [
            for (final u in users)
              () {
                final d = _row(u);
                return [
                  Row(
                    children: [
                      Avatar(s, User(u), size: 30),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${u['name']}', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: n.tx), overflow: TextOverflow.ellipsis),
                            Text('${u['email']}', style: TextStyle(color: n.faint, fontSize: 12), overflow: TextOverflow.ellipsis),
                          ],
                        ),
                      ),
                    ],
                  ),
                  sel(
                    '${d['deptId']}',
                    {for (final x in s.departments) '${x['id']}': '${x['name']}'},
                    (v) => setState(() {
                      d['deptId'] = int.parse(v);
                      d['position'] = fitPosition(s, d['deptId'], null); // đổi phòng thì chọn lại chức vụ
                    }),
                  ),
                  sel(fitPosition(s, d['deptId'], d['position'] as String?), {for (final k in positionsFor(s, d['deptId'])) k: positions[k]!}, (v) => setState(() => d['position'] = v)),
                  Align(alignment: Alignment.centerLeft, child: hrCheck(context, d['isAdmin'] as bool, (v) => setState(() => d['isAdmin'] = v), label: 'Quyền quản trị hệ thống')),
                  Align(alignment: Alignment.centerLeft, child: hrCheck(context, d['isHr'] as bool, (v) => setState(() => d['isHr'] = v), label: 'Quyền Nhân sự')),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      if (u['shared'] == true) const HrChip('Dùng chung', tone: 'acc'),
                      if (u['disabled'] == true)
                        const HrChip('Đã khoá')
                      else if (u['mustChangePw'] == true)
                        const HrChip('Chưa đổi mật khẩu tạm', tone: 'warn')
                      else if (u['totpEnabled'] == true)
                        const HrChip('Có 2 lớp', tone: 'good')
                      else
                        const HrChip('Chưa bật 2 lớp'),
                    ],
                  ),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      Btn('Lưu', onTap: () => _userAct(u, 'save')),
                      if (u['kind'] == null || u['kind'] == 'managed') Btn('Cấp lại mật khẩu', onTap: () => _userAct(u, 'reset')),
                      if (_mail && u['mustChangePw'] == true) Btn('Gửi lại thư mời', onTap: () => _userAct(u, 'invite')),
                      Btn(u['disabled'] == true ? 'Mở khoá' : 'Khoá', kind: BtnKind.danger, onTap: () => _userAct(u, u['disabled'] == true ? 'enable' : 'disable')),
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
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(14), border: Border.all(color: n.line)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Gửi cho $name', style: TextStyle(fontWeight: FontWeight.w700, color: n.tx))),
              Ib('x', tip: 'Đóng', onTap: () => setState(() => _tempPw = null)),
            ],
          ),
          const SizedBox(height: 6),
          Text('Email: $email · Mật khẩu tạm (chỉ hiện một lần):', style: TextStyle(color: n.mut)),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(10)),
            child: SelectableText(pw, style: TextStyle(fontFamily: 'monospace', fontFamilyFallback: const ['BeVietnamPro'], fontSize: 15, letterSpacing: .9, color: n.tx)),
          ),
          const SizedBox(height: 10),
          Btn(
            'Sao chép',
            onTap: () async {
              await Clipboard.setData(ClipboardData(text: 'NeoBusiness\nEmail: $email\nMật khẩu tạm: $pw\nĐịa chỉ: ${s.api.baseUrl}'));
              if (mounted) adminToast(context, 'Đã sao chép');
            },
          ),
        ],
      ),
    );
  }

  Widget _deptPanel(Neo n) {
    // .row của web: các ô .field giãn đều, nút cao 44 ở cuối; hẹp thì xuống dòng
    Widget row(List<Widget> fields, Widget btn) => LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth < fields.length * 170 + 140) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final f in fields) ...[const SizedBox(height: 14), f],
              const SizedBox(height: 12),
              Align(alignment: Alignment.centerLeft, child: btn),
            ],
          );
        }
        return Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final f in fields) ...[Expanded(child: f), const SizedBox(width: 12)],
              btn,
            ],
          ),
        );
      },
    );
    Widget input(TextEditingController c, String? hint, VoidCallback go) => TextField(controller: c, style: hrInputText.copyWith(color: n.tx), decoration: hrInput(context, hint: hint), onSubmitted: (_) => go());
    return AdminPanel(
      'Phòng ban và kênh',
      noteWidget: Text.rich(
        TextSpan(
          children: [
            const TextSpan(text: 'Mỗi phòng ban mới có sẵn kênh #thông-báo, #chung và phòng thoại "phòng-họp". Ảnh và biểu tượng phòng ban sửa ở '),
            WidgetSpan(
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: () => s.go('company'),
                  child: Text('Cài đặt công ty', style: TextStyle(color: n.acct, decoration: TextDecoration.underline, decorationColor: n.acct)),
                ),
              ),
            ),
            const TextSpan(text: '. Mọi người thấy kênh của phòng mình và kênh toàn công ty; người trong Ban lãnh đạo thấy tất cả. Quyền quản trị chỉ để quản lý tài khoản, không tự mở được kênh phòng khác.'),
          ],
        ),
        style: TextStyle(color: n.mut),
      ),
      noteGap: 0,
      children: [
        row([
          hrField(context, 'Phòng ban mới', input(_dName, 'Ví dụ: Kỹ thuật', _createDept)),
          hrField(context, 'Loại', HrSelect(_dKind, const {'normal': 'Phòng ban', 'leadership': 'Ban lãnh đạo'}, (v) => setState(() => _dKind = v))),
        ], Btn('Tạo phòng ban', kind: BtnKind.primary, height: 44, onTap: _createDept)),
        row([
          hrField(context, 'Kênh mới', input(_cName, 'Ví dụ: dự-án-a', _createChannel)),
          hrField(context, 'Loại kênh', HrSelect(_cKind, const {'text': 'Kênh chat', 'voice': 'Phòng thoại (ai cũng nói)', 'meeting': 'Phòng họp (có chủ trì, giơ tay)'}, (v) => setState(() => _cKind = v))),
          hrField(
            context,
            'Thuộc',
            HrSelect(s.departments.any((d) => d['id'] == _cDept) ? '$_cDept' : '', {'': 'Toàn công ty', for (final d in s.departments) '${d['id']}': '${d['name']}'}, (v) => setState(() => _cDept = v.isEmpty ? null : int.parse(v))),
          ),
          hrField(context, 'Mô tả', input(_cTopic, null, _createChannel)),
        ], Btn('Tạo kênh', height: 44, onTap: _createChannel)),
        const SizedBox(height: 14),
        Text(s.departments.map((d) => '${d['name']}${d['kind'] == 'leadership' ? ' (Ban lãnh đạo)' : ''}').join(' · '), style: TextStyle(color: n.faint)),
      ],
    );
  }

  Widget _auditPanel(Neo n) {
    String who(Map a) => '${a['user'] ?? '—'}';
    String act(Map a) => auditActions[a['action']] ?? '${a['action']}';
    final people = {for (final a in _audit) who(a)}.toList()..sort();
    final acts = {for (final a in _audit) '${a['action']}': act(a)};
    final list = _audit.where((a) => (_auditWho.isEmpty || who(a) == _auditWho) && (_auditAct.isEmpty || a['action'] == _auditAct)).toList();
    Widget sel(String v, Map<String, String> o, ValueChanged<String> f) => SizedBox(width: 240, child: HrSelect(v, o, f, height: 34, fontSize: 15, radius: 8, padLeft: 12));
    return AdminPanel(
      'Nhật ký hoạt động',
      children: [
        if (_audit.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                sel(_auditWho, {'': 'Mọi người', for (final p in people) p: p}, (v) => setState(() => _auditWho = v)),
                sel(_auditAct, {'': 'Mọi loại việc', ...Map.fromEntries(acts.entries.toList()..sort((x, y) => x.value.compareTo(y.value)))}, (v) => setState(() => _auditAct = v)),
              ],
            ),
          ),
        if (list.isEmpty) Text(_audit.isEmpty ? 'Chưa có hoạt động nào.' : 'Không có hoạt động nào khớp bộ lọc.', style: TextStyle(color: n.mut)),
        HrTable(
          const ['Lúc', 'Người', 'Việc', 'Chi tiết'],
          [
            for (final a in list)
              [
                Text(_when(a['at'] as int), style: TextStyle(fontSize: 14, color: n.tx)),
                Text(who(a), style: TextStyle(fontSize: 14, color: n.tx)),
                Text(act(a), style: TextStyle(fontSize: 14, color: n.tx)),
                Text(auditDetail(a['detail']), style: TextStyle(fontSize: 14, color: n.mut)),
              ],
          ],
        ),
      ],
    );
  }
}

/// .page-inner.cols của web: khung trang ≥ 1200 thì hai cột (khung [tall] bên trái cao hai hàng, [side] bên phải),
/// các khung [wide] chiếm cả hàng; hẹp hơn thì một cột. Các khung cách nhau 18.
Widget pageCols({Widget? tall, List<Widget> side = const [], List<Widget> wide = const []}) => LayoutBuilder(
  builder: (context, c) {
    final two = c.maxWidth >= 1200 && tall != null && side.isNotEmpty;
    List<Widget> gapped(List<Widget> xs) => [
      for (final (i, x) in xs.indexed) ...[if (i > 0) const SizedBox(height: 18), x],
    ];
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1760),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: gapped([
            if (two)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: tall),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: gapped(side)),
                  ),
                ],
              )
            else ...[?tall, ...side],
            ...wide,
          ]),
        ),
      ),
    );
  },
);

// ---------------------------------------------------------------- Nhóm riêng tư (cột kênh của Chat)

const teamIcons = ['users', 'star', 'rocket', 'bolt', 'lock', 'chart', 'briefcase', 'heart', 'code', 'flag'];
const teamColors = ['#7C5CFF', '#2F6BFF', '#14A38B', '#1F9D55', '#E0884F', '#E5484D', '#D6409F', '#64748B'];

List<Map<String, dynamic>> teamsOf(Store s) => ((s.boot['teams'] ?? []) as List).map((t) => (t as Map).cast<String, dynamic>()).toList();
bool canEmergencyOf(Store s) => s.boot['canEmergency'] == true;

/// Biểu tượng nhóm .team-ic: ô bo 30%, nền chuyển màu nhóm, biểu tượng trắng, bóng màu nhóm.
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
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: const Alignment(-.75, -1), end: const Alignment(.75, 1), colors: [Color.lerp(col, Colors.white, .2)!, col]),
        borderRadius: BorderRadius.circular((size + 8) * .3),
        boxShadow: [BoxShadow(color: col.withValues(alpha: .4), blurRadius: 8, offset: const Offset(0, 2))],
      ),
      child: NeoIcon(t['icon'] as String? ?? 'users', size: size - 2, color: Colors.white),
    );
  }
}

/// Tạo nhóm (teamId null) hoặc mở cài đặt nhóm (thành viên, truy cập khẩn cấp, sửa, xoá, rời).
/// Gắn vào nút "+" và bánh răng của mục "Nhóm riêng tư" trong cột kênh.
Future<void> showTeamDialog(BuildContext context, Store store, {int? teamId}) => showWebModal(context, builder: (_) => teamId == null ? _TeamForm(store, null) : _TeamSettings(store, teamId));

/// Danh sách mọi nhóm riêng tư trong công ty, để mở truy cập khẩn cấp (chỉ khi boot.canEmergency: quản trị viên / Chủ tịch).
Future<void> showAllTeamsDialog(BuildContext context, Store store) async {
  try {
    final r = await store.api.get('/api/admin/teams') as Map;
    if (!context.mounted) return;
    await showWebModal(context, builder: (_) => _AllTeams(store, (r['teams'] as List).map((t) => (t as Map).cast<String, dynamic>()).toList()));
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

/// Tiêu đề .sub-h (11px chữ hoa --faint), có thể kèm nút bên phải.
Widget _subH(BuildContext context, String t, [Widget? trailing]) => Padding(
  padding: const EdgeInsets.only(top: 12, bottom: 6),
  child: Row(
    children: [
      Expanded(child: Text(t.toUpperCase(), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .66, color: context.neo.faint))),
      ?trailing,
    ],
  ),
);

/// Chọn nhiều người (userPicker của web): ô tìm, danh sách có ô đánh dấu, số đã chọn; khung viền bo 12.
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
    void flip(int id) => setState(() => widget.chosen.contains(id) ? widget.chosen.remove(id) : widget.chosen.add(id));
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(border: Border.all(color: n.line), borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WSearch(hint: 'Tìm theo tên hoặc phòng ban', onChanged: (v) => setState(() => _q = v)),
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: list.isEmpty
                ? Padding(padding: const EdgeInsets.all(8), child: Text('Không tìm thấy ai.', style: TextStyle(color: n.mut)))
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final u in list)
                        _HoverRow(
                          onTap: () => flip(u.id),
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          radius: 8,
                          child: Row(
                            children: [
                              Avatar(s, u, size: 28, online: s.online.contains(u.id)),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(u.name, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: n.tx)),
                                    Text('${positions[u.position] ?? ''} · ${dept(u)}', style: TextStyle(color: n.mut, fontSize: 12)),
                                  ],
                                ),
                              ),
                              hrCheck(context, widget.chosen.contains(u.id), (_) => flip(u.id)),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(widget.chosen.isEmpty ? 'Chưa chọn ai' : 'Đã chọn ${widget.chosen.length} người', style: TextStyle(color: n.mut, fontSize: 12)),
          ),
        ],
      ),
    );
  }
}

/// Dòng rê chuột thì nền --card2 (.up-row, .tm-row, .at-row).
class _HoverRow extends StatefulWidget {
  const _HoverRow({required this.child, this.onTap, this.padding = const EdgeInsets.all(8), this.radius = 10});
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final double radius;
  @override
  State<_HoverRow> createState() => _HoverRowState();
}

class _HoverRowState extends State<_HoverRow> {
  bool _h = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: widget.onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
    onEnter: (_) => setState(() => _h = true),
    onExit: (_) => setState(() => _h = false),
    child: GestureDetector(
      onTap: widget.onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: widget.padding,
        decoration: BoxDecoration(color: _h ? context.neo.card2 : null, borderRadius: BorderRadius.circular(widget.radius)),
        child: widget.child,
      ),
    ),
  );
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
    return ModalBody(
      title: edit ? 'Sửa nhóm' : 'Tạo nhóm riêng tư',
      icon: edit ? 'edit' : 'lock',
      children: [
        const SizedBox(height: 14),
        ListenableBuilder(
          listenable: _name,
          builder: (_, _) => Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(12)),
            child: Row(
              children: [
                TeamIcon({'icon': _icon, 'color': _color}, size: 30),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(_name.text.isEmpty ? 'Tên nhóm' : _name.text, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17, color: n.tx), overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Fl('Tên nhóm', TextField(controller: _name, autofocus: autoKeyboard, maxLength: 50, style: TextStyle(fontSize: 15, color: n.tx), decoration: flInput(context, hint: 'Ví dụ: Dự án Sao Mai').copyWith(counterText: ''))),
        const SizedBox(height: 12),
        Fl('Mô tả', TextField(controller: _desc, maxLength: 200, style: TextStyle(fontSize: 15, color: n.tx), decoration: flInput(context, hint: 'Nhóm làm gì? (không bắt buộc)').copyWith(counterText: ''))),
        const SizedBox(height: 12),
        Fl(
          'Biểu tượng',
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final k in teamIcons)
                  Semantics(
                    button: true,
                    selected: k == _icon,
                    label: k,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        onTap: () => setState(() => _icon = k),
                        child: Container(
                          width: 38,
                          height: 38,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: n.card,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: k == _icon ? n.acc : n.line),
                            boxShadow: k == _icon ? [BoxShadow(color: n.acc.withValues(alpha: .25), spreadRadius: 3)] : null,
                          ),
                          child: NeoIcon(k, size: 18, color: k == _icon ? n.acct : n.mut),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Fl(
          'Màu',
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final c in teamColors)
                  Semantics(
                    button: true,
                    selected: c == _color,
                    label: 'Màu $c',
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        onTap: () => setState(() => _color = c),
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: hexColor(c),
                            shape: BoxShape.circle,
                            border: Border.all(color: c == _color ? n.card : Colors.transparent, width: 3),
                            boxShadow: c == _color ? [BoxShadow(color: n.tx, spreadRadius: 2)] : null,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (!edit) ...[const SizedBox(height: 12), Fl('Mời thành viên', _UserPicker(s, _chosen))],
        const SizedBox(height: 12),
        Text.rich(
          TextSpan(
            children: [
              WidgetSpan(alignment: PlaceholderAlignment.middle, child: NeoIcon('lock', size: 13, color: n.mut)),
              const TextSpan(text: ' Chỉ thành viên nhóm xem được tin nhắn, phòng thoại và kho file của nhóm. Ban lãnh đạo cũng không tự xem được.'),
            ],
          ),
          style: TextStyle(color: n.mut, fontSize: 13),
        ),
        formActions([Btn('Huỷ', onTap: () => Navigator.pop(context)), Btn(edit ? 'Lưu' : 'Tạo nhóm', kind: BtnKind.primary, onTap: _busy ? null : _submit)]),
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
      icon: 'trash',
      note: 'Toàn bộ tin nhắn, phòng thoại và kho file của nhóm sẽ bị xoá vĩnh viễn, không khôi phục được.',
      ok: 'Xoá vĩnh viễn',
      danger: true,
    );
    if (v == null) return;
    await _do(() => s.api.post('/api/teams/${t['id']}/delete', {'confirm': v.$1}), 'Đã xoá nhóm', close: true);
  }

  Future<void> _add(Map t) async {
    final chosen = <int>{};
    final ok = await showWebModal<bool>(
      context,
      builder: (c) => ModalBody(
        title: 'Thêm người vào ${t['name']}',
        icon: 'plus',
        children: [
          const SizedBox(height: 6),
          _UserPicker(s, chosen, exclude: (t['members'] as List).cast<int>()),
          formActions([Btn('Huỷ', onTap: () => Navigator.pop(c)), Btn('Thêm', kind: BtnKind.primary, onTap: () => Navigator.pop(c, true))]),
        ],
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
          return ModalBody(
            title: 'Nhóm riêng tư',
            children: [const SizedBox(height: 12), Text('Nhóm không còn hoặc bạn không còn trong nhóm.', style: TextStyle(color: n.mut))],
          );
        }
        final owner = t['role'] == 'owner';
        final em = t['emergency'] as Map?;
        final members = (t['members'] as List).cast<int>();
        String dept(User u) => s.departments.where((d) => d['id'] == u.deptId).firstOrNull?['name'] as String? ?? '';
        return ModalBody(
          title: '${t['name']}',
          titleWidget: Row(
            children: [
              TeamIcon(t),
              const SizedBox(width: 8),
              Flexible(child: Text('${t['name']}', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: n.tx))),
            ],
          ),
          children: [
            const SizedBox(height: 12),
            if ('${t['description'] ?? ''}'.isNotEmpty) ...[Text('${t['description']}', style: TextStyle(color: n.mut)), const SizedBox(height: 12)],
            if (t['readOnly'] == true && em != null) ...[
              _EmBanner(
                text: 'Bạn đang xem nhóm này bằng truy cập khẩn cấp (chỉ đọc) đến ${_when(em['until'] as int)}.',
                action: Btn('Kết thúc ngay', small: true, onTap: () => _do(() => s.api.post('/api/emergency/${em['id']}/end'), 'Đã kết thúc truy cập khẩn cấp', close: true)),
              ),
              const SizedBox(height: 12),
            ],
            _subH(context, 'Thành viên · ${members.length}', owner ? Btn('Thêm người', icon: 'plus', iconSize: 14, small: true, onTap: () => _add(t)) : null),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 300),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final uid in members)
                      () {
                        final u = s.userById(uid);
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: _HoverRow(
                            child: Row(
                              children: [
                                Avatar(s, u, size: 32, online: s.online.contains(uid)),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(u.name, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: n.tx), overflow: TextOverflow.ellipsis),
                                      Text('${positions[u.position] ?? ''} · ${dept(u)}', style: TextStyle(color: n.mut, fontSize: 12), overflow: TextOverflow.ellipsis),
                                    ],
                                  ),
                                ),
                                if (uid == t['ownerId'])
                                  const WChip('Trưởng nhóm', icon: 'star')
                                else if (owner) ...[
                                  const SizedBox(width: 10),
                                  Flexible(
                                    child: Wrap(
                                      alignment: WrapAlignment.end,
                                      spacing: 10,
                                      runSpacing: 6,
                                      children: [
                                        Btn(
                                          _sure == 'owner:$uid' ? 'Xác nhận giao?' : 'Giao trưởng nhóm',
                                          small: true,
                                          tip: 'Chuyển quyền trưởng nhóm',
                                          onTap: () {
                                            if (_twice('owner:$uid')) _do(() => s.api.post('/api/teams/${t['id']}/owner', {'userId': uid}), '${u.name} giờ là trưởng nhóm', close: true);
                                          },
                                        ),
                                        Btn(
                                          _sure == 'kick:$uid' ? 'Bấm lần nữa' : 'Mời ra',
                                          small: true,
                                          kind: BtnKind.danger,
                                          onTap: () {
                                            if (!_twice('kick:$uid')) return;
                                            _do(
                                              () => s.api.post('/api/teams/${t['id']}/members', {
                                                'remove': [uid],
                                              }),
                                              'Đã mời ${u.name} ra khỏi nhóm',
                                            );
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      }(),
                  ],
                ),
              ),
            ),
            _subH(context, 'Lịch sử truy cập khẩn cấp'),
            if (_log.isEmpty) Text('Chưa ai dùng truy cập khẩn cấp với nhóm này.', style: TextStyle(color: n.mut, fontSize: 13)),
            for (final e in _log)
              Container(
                margin: const EdgeInsets.only(bottom: 2),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(color: e['active'] == true ? n.bad.withValues(alpha: .1) : null, borderRadius: BorderRadius.circular(10)),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    NeoIcon(e['active'] == true ? 'eye' : 'clock', size: 15, color: e['active'] == true ? n.bad : n.mut),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(text: '${e['name']}', style: TextStyle(fontWeight: FontWeight.w700, color: n.tx)),
                                TextSpan(text: ' · ${_when(e['at'] as int)}'),
                                if (e['active'] == true)
                                  TextSpan(text: ' · đang xem đến ${hhmm(DateTime.fromMillisecondsSinceEpoch(e['until'] as int))}', style: TextStyle(fontWeight: FontWeight.w700, color: n.bad))
                                else
                                  TextSpan(text: e['endedAt'] != null ? ' · đã kết thúc' : ' · đã hết hạn'),
                              ],
                            ),
                            style: TextStyle(fontSize: 13, color: n.mut),
                          ),
                          const SizedBox(height: 2),
                          Text('Lý do: ${e['reason']}', style: TextStyle(fontSize: 10.8, color: n.mut)),
                        ],
                      ),
                    ),
                    if (e['active'] == true && canEmergencyOf(s)) Btn('Kết thúc', small: true, onTap: () => _do(() => s.api.post('/api/emergency/${e['id']}/end'), 'Đã kết thúc truy cập khẩn cấp', close: true)),
                  ],
                ),
              ),
            const SizedBox(height: 18),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 12,
              runSpacing: 8,
              children: [
                if (owner) ...[
                  Btn('Xoá nhóm', icon: 'trash', iconSize: 15, kind: BtnKind.danger, onTap: () => _delete(t)),
                  Btn(
                    'Sửa thông tin',
                    icon: 'edit',
                    iconSize: 15,
                    onTap: () {
                      Navigator.pop(context);
                      showWebModal(context, builder: (_) => _TeamForm(s, t));
                    },
                  ),
                ],
                if (t['role'] != null)
                  Btn(
                    _sure == 'leave' ? 'Bấm lần nữa để rời' : 'Rời nhóm',
                    icon: 'logout',
                    iconSize: 15,
                    onTap: () async {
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
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

/// .em-banner: nền đỏ nhạt, viền đỏ, chữ 13, biểu tượng mắt.
class _EmBanner extends StatelessWidget {
  const _EmBanner({required this.text, required this.action});
  final String text;
  final Widget action;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: mix(n.bad, .12, n.card2),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: n.bad.withValues(alpha: .35)),
      ),
      child: Row(
        children: [
          NeoIcon('eye', size: 16, color: n.bad),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: TextStyle(fontSize: 13, color: n.tx))),
          const SizedBox(width: 10),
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
      icon: 'alert',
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
    String day(int ms) => dayMonth(DateTime.fromMillisecondsSinceEpoch(ms));

    return ModalBody(
      title: 'Nhóm riêng tư trong ${store.company['name'] ?? ''}',
      icon: 'shield',
      children: [
        const SizedBox(height: 10),
        Text.rich(
          TextSpan(
            children: [
              const TextSpan(text: 'Bạn thấy tên và số người của mỗi nhóm, không thấy nội dung. Khi thật sự cần (khiếu nại, điều tra, nhân sự nghỉ đột xuất…), mở '),
              TextSpan(text: 'truy cập khẩn cấp', style: TextStyle(fontWeight: FontWeight.w700, color: n.mut)),
              const TextSpan(text: ': chỉ đọc, có thời hạn, cả nhóm được báo ngay kèm lý do và lưu vào nhật ký.'),
            ],
          ),
          style: TextStyle(color: n.mut, fontSize: 13),
        ),
        const SizedBox(height: 12),
        if (teams.isEmpty) Text('Công ty chưa có nhóm riêng tư nào.', style: TextStyle(color: n.mut)),
        for (final t in teams)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: _HoverRow(
              child: Row(
                children: [
                  TeamIcon(t),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${t['name']}', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: n.tx)),
                        Text(
                          'Trưởng nhóm ${t['ownerName']} · ${t['memberCount']} người · tạo ${day(t['createdAt'] as int)}${t['lastEmergency'] != null ? ' · lần khẩn cấp gần nhất ${day(t['lastEmergency'] as int)}' : ''}',
                          style: TextStyle(color: n.mut, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (t['isMember'] == true)
                    Btn(
                      'Mở nhóm',
                      small: true,
                      onTap: () {
                        Navigator.pop(context);
                        _openTeamChat(store, t['id'] as int);
                      },
                    )
                  else if (t['emergency'] != null) ...[
                    HrChip('đang xem đến ${hhmm(DateTime.fromMillisecondsSinceEpoch((t['emergency'] as Map)['until'] as int))}', tone: 'bad'),
                    const SizedBox(width: 10),
                    Btn(
                      'Mở',
                      small: true,
                      onTap: () {
                        Navigator.pop(context);
                        _openTeamChat(store, t['id'] as int);
                      },
                    ),
                  ] else
                    Btn('Truy cập khẩn cấp', icon: 'alert', iconSize: 14, small: true, kind: BtnKind.danger, onTap: () => _emergency(context, t)),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Hộp hỏi một dòng chữ (askText của web). Trả về (chữ, số giờ) hoặc null khi huỷ.
Future<(String, int)?> _askText(BuildContext context, String title, String label, {String? icon, String? note, String ok = 'Lưu', bool danger = false, bool area = false, bool hours = false}) {
  final c = TextEditingController();
  var h = 24;
  return showWebModal<(String, int)>(
    context,
    builder: (ctx) {
      final n = ctx.neo;
      void done() {
        if (c.text.trim().isNotEmpty) Navigator.pop(ctx, (c.text.trim(), h));
      }

      return StatefulBuilder(
        builder: (ctx, set) => ModalBody(
          title: title,
          icon: icon,
          children: [
            const SizedBox(height: 14),
            if (note != null) ...[Text(note, style: TextStyle(color: n.mut)), const SizedBox(height: 12)],
            Fl(
              label,
              TextField(
                controller: c,
                autofocus: true,
                minLines: area ? 3 : 1,
                maxLines: area ? 5 : 1,
                maxLength: 300,
                style: TextStyle(fontSize: 15, color: n.tx),
                decoration: flInput(ctx).copyWith(counterText: ''),
                onSubmitted: area ? null : (_) => done(),
              ),
            ),
            if (hours) ...[
              const SizedBox(height: 12),
              Fl('Thời hạn', HrSelect('$h', const {'1': '1 giờ', '4': '4 giờ', '24': '24 giờ', '72': '3 ngày'}, (v) => set(() => h = int.parse(v)), height: 42, fontSize: 15, padLeft: 12)),
            ],
            formActions([Btn('Huỷ', onTap: () => Navigator.pop(ctx)), Btn(ok, kind: danger ? BtnKind.danger : BtnKind.primary, onTap: done)]),
          ],
        ),
      );
    },
  ); // shortcut: không dispose c (hộp còn chạy hiệu ứng đóng); bộ nhớ nhỏ, GC tự thu
}
