import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart';
import 'jobs.dart';
import 'login.dart';
import 'platform.dart';
import 'settings.dart';

/// Ảnh công ty (coFace của web): ảnh đại diện, không có thì chữ cái đầu.
Widget coFace(Store s, Map c, double size) => Avatar(s, User({'id': c['id'] ?? 0, 'name': c['name'] ?? '', 'avatar': c['avatar']}), size: size);

/// Mở link mời `/join/mã` (askJoin của web): xem trước công ty rồi gửi yêu cầu tham gia.
/// Chưa đăng nhập: nhớ mã vào [Store.pendingJoin]; trả về true nếu người dùng chọn "Tạo tài khoản", false nếu "Đăng nhập".
Future<bool?> askJoin(BuildContext context, Store s, String code) async {
  final Map info;
  try {
    info = await s.api.get('/api/join/${Uri.encodeComponent(code)}') as Map;
  } on ApiError catch (e) {
    if (s.pendingJoin == code) s.pendingJoin = null;
    if (context.mounted) hrToast(context, e.message, 6000);
    return null;
  }
  if (s.pendingJoin == code) s.pendingJoin = null;
  if (!context.mounted) return null;
  final signedIn = s.phase == Phase.noCompany || s.phase == Phase.ready;
  final r = await showDialog<Object>(context: context, builder: (_) => _JoinDialog(s, code, info, signedIn));
  if (!signedIn) {
    if (r is bool && info['active'] == true) s.pendingJoin = code;
    return r is bool ? r : null;
  }
  if (r is Map && context.mounted) {
    hrToast(context, r['already'] == true ? 'Bạn đã ở trong công ty này' : 'Đã gửi yêu cầu. Nhân sự duyệt xong là bạn vào được công ty.', 6000);
    if (r['already'] == true) await s.refresh();
  }
  return null;
}

class _JoinDialog extends StatefulWidget {
  const _JoinDialog(this.s, this.code, this.info, this.signedIn);
  final Store s;
  final String code;
  final Map info;
  final bool signedIn;
  @override
  State<_JoinDialog> createState() => _JoinDialogState();
}

class _JoinDialogState extends State<_JoinDialog> {
  final _note = TextEditingController();
  bool _busy = false;
  String? _err;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      final r = await widget.s.api.post('/api/join/${Uri.encodeComponent(widget.code)}', {'note': _note.text});
      if (mounted) Navigator.pop(context, r);
    } on ApiError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final c = (widget.info['company'] as Map?) ?? {};
    final active = widget.info['active'] == true;
    final dept = widget.info['dept'];
    return AlertDialog(
      title: Text('Tham gia ${c['name'] ?? ''}'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              coFace(widget.s, c, 64),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text('${c['name'] ?? ''}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                    if (c['badge'] != null) Tooltip(message: '${c['badgeName'] ?? 'Đã xác minh'}', child: Icon(Icons.verified, size: 16, color: n.acc)),
                  ]),
                  const SizedBox(height: 4),
                  Text('${c['members'] ?? 0} thành viên${dept != null ? ' · mời vào phòng $dept' : ''}', style: TextStyle(color: n.mut)),
                  if ('${c['description'] ?? ''}'.isNotEmpty) ...[const SizedBox(height: 8), Text('${c['description']}')],
                ]),
              ),
            ]),
            const SizedBox(height: 14),
            if (!active)
              Text('Link mời này đã hết hạn hoặc bị tắt. Xin Nhân sự công ty link mới.', style: TextStyle(color: n.bad))
            else if (!widget.signedIn)
              Text('Đăng nhập hoặc tạo tài khoản cá nhân, rồi gửi yêu cầu tham gia. Nhân sự công ty sẽ xem và duyệt.', style: TextStyle(color: n.mut))
            else ...[
              TextField(
                controller: _note,
                maxLength: 300,
                decoration: const InputDecoration(labelText: 'Lời nhắn cho Nhân sự (không bắt buộc)', hintText: 'Ví dụ: Em là Lan, nhân viên kinh doanh mới', counterText: ''),
              ),
              const SizedBox(height: 8),
              Text('Nhân sự công ty sẽ xem và duyệt. Được duyệt xong, công ty hiện trong app của bạn.', style: TextStyle(color: n.mut, fontSize: 13)),
            ],
            if (_err != null) ...[const SizedBox(height: 10), Text(_err!, style: TextStyle(color: n.bad))],
          ]),
        ),
      ),
      actions: [
        if (!active)
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Đóng'))
        else if (!widget.signedIn) ...[
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Tôi đã có tài khoản')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Tạo tài khoản')),
        ] else ...[
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
          FilledButton(onPressed: _busy ? null : _send, child: const Text('Gửi yêu cầu tham gia')),
        ],
      ],
    );
  }
}

/// Điện thoại đã đăng nhập xác nhận cho máy tính đăng nhập bằng mã QR (pendingQrApprove của web).
/// App chưa có camera: người dùng dán link /ql/… hoặc nhập mã hiện dưới mã QR.
Future<void> approveQrLogin(BuildContext context, Store s, String idOrLink) async {
  final p = parseLink(idOrLink);
  final id = p != null && p.$1 == 'ql' ? p.$2 : idOrLink.trim();
  final Map info;
  try {
    info = await s.api.get('/api/qrlogin/${Uri.encodeComponent(id)}/info') as Map;
  } on ApiError catch (e) {
    if (context.mounted) hrToast(context, e.message, 6000);
    return;
  }
  if (!context.mounted) return;
  final n = context.neo;
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Đăng nhập trên thiết bị khác?'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(Icons.language, size: 28, color: n.mut),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${info['device']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                Text('Địa chỉ IP ${info['ip']} · ${hhmm(DateTime.fromMillisecondsSinceEpoch((info['at'] ?? 0) as int))}', style: TextStyle(color: n.mut, fontSize: 12)),
              ]),
            ),
          ]),
          const SizedBox(height: 14),
          Text('Thiết bị này sẽ đăng nhập bằng tài khoản ${s.me['email'] ?? ''}. Chỉ đồng ý nếu chính bạn vừa mở trang đăng nhập trên máy đó.'),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: Text('Từ chối', style: TextStyle(color: n.bad))),
        FilledButton.icon(onPressed: () => Navigator.pop(d, true), icon: const Icon(Icons.check, size: 16), label: const Text('Đồng ý')),
      ],
    ),
  );
  if (ok == null) return;
  try {
    await s.api.post('/api/qrlogin/${Uri.encodeComponent(id)}/approve', {'approve': ok});
    if (context.mounted) hrToast(context, ok ? 'Đã cho phép đăng nhập' : 'Đã từ chối');
  } on ApiError catch (e) {
    if (context.mounted) hrToast(context, e.message);
  }
}

/// Hộp nhập link / mã đăng nhập QR rồi xác nhận (app chưa quét camera).
Future<void> askQrApprove(BuildContext context, Store s) async {
  final c = TextEditingController();
  final v = await showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Xác nhận đăng nhập bằng mã QR'),
      content: SizedBox(
        width: 420,
        child: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Link quét được hoặc mã ghi dưới mã QR', hintText: 'https://…/ql/…'),
          onSubmitted: (x) => Navigator.pop(d, x),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('Huỷ')),
        FilledButton(onPressed: () => Navigator.pop(d, c.text), child: const Text('Tiếp tục')),
      ],
    ),
  );
  c.dispose();
  if (v != null && v.trim().isNotEmpty && context.mounted) await approveQrLogin(context, s, v);
}

/// Chính sách quyền riêng tư (PRIVACY_HTML của web).
Future<void> showPrivacy(BuildContext context) {
  final n = context.neo;
  Widget h(String t) => Padding(padding: const EdgeInsets.only(top: 14, bottom: 6), child: Text(t, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)));
  Widget p(String t) => Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(t, style: const TextStyle(height: 1.45)));
  Widget li(String t) => Padding(
    padding: const EdgeInsets.only(left: 6, bottom: 4),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('•  '), Expanded(child: Text(t, style: const TextStyle(height: 1.45)))]),
  );
  return showDialog(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Chính sách quyền riêng tư'),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Bản mẫu do NeoBusiness cung cấp. Công ty vận hành nền tảng nên rà soát cùng luật sư trước khi công bố chính thức.', style: TextStyle(color: n.mut)),
            h('1. Dữ liệu chúng tôi lưu'),
            li('Thông tin tài khoản: họ tên, email, ảnh đại diện, chức vụ, phòng ban do công ty bạn cấp.'),
            li('Nội dung bạn tạo: tin nhắn, tệp, lịch, công việc, đơn từ, hợp đồng.'),
            li('Chấm công: giờ vào / ra, cách chấm (WiFi, mã QR, ứng dụng) và địa chỉ IP lúc chấm.'),
            li('Nhật ký đăng nhập và thao tác quản trị để bảo mật.'),
            p('Âm thanh và hình ảnh cuộc gọi đi thẳng giữa các máy (WebRTC), máy chủ không ghi lại.'),
            h('2. Ai xem được'),
            li('Tin nhắn riêng: chỉ hai người trong cuộc. Quản trị viên không đọc được.'),
            li('Kênh phòng ban: thành viên phòng và Ban lãnh đạo. Nhóm riêng tư: chỉ thành viên nhóm; truy cập khẩn cấp bắt buộc ghi lý do, có thời hạn và báo cho cả nhóm.'),
            li('Chấm công, đơn từ: bạn, người duyệt, Nhân sự, Ban lãnh đạo của công ty.'),
            h('3. Lưu ở đâu'),
            p('Trên máy chủ do công ty vận hành nền tảng quản lý. Không bán hay chia sẻ cho bên thứ ba quảng cáo.'),
            h('4. Quyền của bạn'),
            li('Xem và tải về dữ liệu cá nhân: Cài đặt người dùng > Quyền riêng tư > Tải dữ liệu của tôi.'),
            li('Sửa hồ sơ trong Cài đặt người dùng.'),
            li('Xoá tài khoản: tin nhắn riêng, tệp cá nhân, ảnh và thông tin hồ sơ bị xoá. Hồ sơ công việc (chấm công, đơn từ, việc được giao, hợp đồng, tin trong kênh công ty) được công ty giữ lại theo nghĩa vụ lao động, kế toán, và hiển thị là "Người dùng đã xoá".'),
            li('Phản đối, hạn chế xử lý: liên hệ quản trị viên công ty hoặc nhà vận hành nền tảng.'),
            p('Chính sách tham chiếu Nghị định 13/2023/NĐ-CP về bảo vệ dữ liệu cá nhân.'),
          ]),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Đóng'))],
    ),
  );
}

/// Trang của tài khoản chưa thuộc công ty nào (renderPersonal của web): Bắt đầu · Tìm việc · Gói cá nhân · Tài khoản.
/// Chủ nền tảng không thuộc công ty (PLAT_ONLY): Quản lý nền tảng · Tài khoản.
class PersonalShell extends StatefulWidget {
  const PersonalShell(this.store, {super.key});
  final Store store;
  @override
  State<PersonalShell> createState() => _PersonalShellState();
}

class _PersonalShellState extends State<PersonalShell> {
  Store get s => widget.store;
  late String _tab = _platOnly ? 'platform' : 'start';
  Timer? _poll;
  int _startKey = 0; // đổi để tải lại tab Bắt đầu

  bool get _platOnly => s.me['isPlatformAdmin'] == true;

  List<(String, String, IconData, bool)> get _tabs => _platOnly
      ? [('platform', 'Quản lý nền tảng', Icons.public, false), ('account', 'Tài khoản', Icons.person_outline, false)]
      : [
          ('start', 'Bắt đầu', Icons.home_outlined, false),
          if (s.features['jobs'] == true) ('jobs', 'Tìm việc', Icons.work_outline, true),
          if (s.features['plans'] == true) ('plan', 'Gói cá nhân', Icons.workspace_premium_outlined, false),
          ('account', 'Tài khoản', Icons.person_outline, false),
        ];

  @override
  void initState() {
    super.initState();
    // được Nhân sự duyệt thì tự vào công ty (web hỏi lại /api/state mỗi 20 giây)
    _poll = Timer.periodic(const Duration(seconds: 20), (_) async {
      try {
        final st = await s.api.get('/api/state') as Map;
        final cos = (st['companies'] ?? []) as List;
        if (cos.isNotEmpty && mounted) {
          _poll?.cancel();
          hrToast(context, 'Bạn đã được nhận vào ${(cos.first as Map)['name']}', 6000);
          await s.refresh();
        }
      } catch (_) {}
    });
    final code = s.pendingJoin;
    if (code != null) WidgetsBinding.instance.addPostFrameCallback((_) => _join(code));
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _join(String code) async {
    await askJoin(context, s, code);
    if (mounted) setState(() => _startKey++);
  }

  Widget _body() => switch (_tab) {
    'jobs' => JobsPage(s),
    'plan' => _PlanTab(s),
    'account' => SettingsPage(s),
    'platform' => PlatformPage(s),
    _ => _StartTab(s, key: ValueKey(_startKey), onJoin: _join, onJobs: () => setState(() => _tab = 'jobs')),
  };

  Widget _tabButton((String, String, IconData, bool) t) {
    final n = context.neo;
    final on = _tab == t.$1;
    return Material(
      color: on ? n.acc.withValues(alpha: .18) : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() => _tab = t.$1),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(t.$3, size: 18, color: on ? n.acct : n.mut),
            const SizedBox(width: 6),
            Text(t.$2, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: on ? n.acct : n.mut)),
            if (t.$4) ...[const SizedBox(width: 6), const HrChip('Beta', tone: 'warn')],
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tabs = _tabs;
    if (!tabs.any((t) => t.$1 == _tab)) _tab = tabs.first.$1;
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 760;
      final brand = Row(mainAxisSize: MainAxisSize.min, children: [
        ClipRRect(borderRadius: BorderRadius.circular(7), child: Image.asset('assets/icon.png', width: 28, height: 28)),
        const SizedBox(width: 8),
        const Wordmark(size: 18),
      ]);
      final themeBtn = IconButton(
        tooltip: dark ? 'Giao diện sáng' : 'Giao diện tối',
        onPressed: () => s.toggleTheme(dark),
        icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined, color: n.mut),
      );
      final top = Container(
        padding: EdgeInsets.symmetric(horizontal: wide ? 24 : 12, vertical: 8),
        decoration: BoxDecoration(color: n.rail, border: Border(bottom: BorderSide(color: n.line))),
        child: Row(children: [
          if (wide) ...[
            brand,
            const SizedBox(width: 14),
            Expanded(child: Wrap(spacing: 4, runSpacing: 4, children: [for (final t in tabs) _tabButton(t)])),
          ] else
            Expanded(child: Align(alignment: Alignment.centerLeft, child: FittedBox(fit: BoxFit.scaleDown, child: brand))),
          IconButton(tooltip: 'Xác nhận đăng nhập bằng mã QR', onPressed: () => askQrApprove(context, s), icon: Icon(Icons.qr_code_2, color: n.mut)),
          themeBtn,
          wide
              ? OutlinedButton.icon(onPressed: s.logout, icon: const Icon(Icons.logout, size: 15), label: const Text('Đăng xuất'))
              : IconButton(tooltip: 'Đăng xuất', onPressed: s.logout, icon: Icon(Icons.logout, color: n.mut)),
        ]),
      );
      return Scaffold(
        body: SafeArea(child: Column(children: [top, Expanded(child: _body())])),
        bottomNavigationBar: wide
            ? null
            : NavigationBar(
                selectedIndex: tabs.indexWhere((t) => t.$1 == _tab),
                onDestinationSelected: (i) => setState(() => _tab = tabs[i].$1),
                destinations: [for (final t in tabs) NavigationDestination(icon: Icon(t.$3), label: t.$2)],
              ),
      );
    });
  }
}

/// Khung trang giữa, rộng tối đa như .page-inner của web.
Widget _page(List<Widget> children) => LayoutBuilder(
  builder: (context, c) => SingleChildScrollView(
    padding: EdgeInsets.symmetric(horizontal: c.maxWidth >= 760 ? 28 : 14, vertical: 22),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 980),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    ),
  ),
);

class _StartTab extends StatefulWidget {
  const _StartTab(this.s, {super.key, required this.onJoin, required this.onJobs});
  final Store s;
  final Future<void> Function(String code) onJoin;
  final VoidCallback onJobs;
  @override
  State<_StartTab> createState() => _StartTabState();
}

class _StartTabState extends State<_StartTab> {
  Store get s => widget.s;
  final _code = TextEditingController();
  List<Map> _reqs = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await s.api.get('/api/me/joins') as Map;
      _reqs = ((r['requests'] ?? []) as List).cast<Map>();
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> _go() async {
    final p = parseLink(_code.text);
    if (p == null || p.$1 != 'join') return hrToast(context, 'Link mời chưa đúng. Link có dạng …/join/xxxxxx');
    await widget.onJoin(p.$2);
  }

  Future<void> _cancel(Map r) async {
    try {
      await s.api.post('/api/me/joins/${r['id']}/cancel');
      await _load();
    } on ApiError catch (e) {
      if (mounted) hrToast(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final biz = s.state['signupBusiness'] == true;
    const st = {'pending': ('Chờ duyệt', 'warn'), 'approved': ('Đã nhận', 'good'), 'rejected': ('Bị từ chối', 'bad'), 'cancelled': ('Đã huỷ', '')};
    final join = hrPanel(context, title: 'Tham gia công ty', icon: Icons.groups_outlined, children: [
      Text('Nhân sự công ty gửi cho bạn link hoặc mã QR. Dán link mời vào đây để gửi yêu cầu tham gia.', style: TextStyle(color: n.mut)),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: TextField(
            controller: _code,
            decoration: const InputDecoration(hintText: 'Dán link mời, ví dụ https://bexbusiness.xyz/join/Ab3dE9'),
            onSubmitted: (_) => _go(),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton(onPressed: _go, child: const Text('Tiếp tục')),
      ]),
    ]);
    final mk = hrPanel(context, title: 'Lập công ty của bạn', icon: Icons.business_outlined, children: [
      Text('Bạn là chủ doanh nghiệp? Tạo công ty rồi gửi link mời cho nhân viên.', style: TextStyle(color: n.mut)),
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(onPressed: () => showDialog(context: context, builder: (_) => _MakeCompany(s)), icon: const Icon(Icons.add, size: 16), label: const Text('Tạo công ty')),
      ),
    ]);
    return LayoutBuilder(builder: (context, c) {
      final two = c.maxWidth >= 820 && biz;
      return _page([
        Text('Chào ${s.me['name'] ?? ''}!', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text('Bạn đang dùng tài khoản cá nhân. Vào công ty bằng link mời${biz ? ', hoặc lập công ty của riêng bạn' : ''}.', style: TextStyle(color: n.mut)),
        const SizedBox(height: 18),
        if (two)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: join), const SizedBox(width: 16), Expanded(child: mk)])
        else ...[join, if (biz) mk],
        if (_reqs.isNotEmpty)
          hrPanel(context, title: 'Yêu cầu tham gia của bạn', children: [
            for (final r in _reqs)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  coFace(s, (r['company'] ?? {}) as Map, 36),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${(r['company'] as Map?)?['name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text('Gửi ${hrWhen((r['createdAt'] ?? 0) as int)}${'${r['decideNote'] ?? ''}'.isNotEmpty ? ' · ${r['decideNote']}' : ''}', style: TextStyle(color: n.mut, fontSize: 12)),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  HrChip(st[r['status']]?.$1 ?? '${r['status']}', tone: st[r['status']]?.$2 ?? ''),
                  if (r['status'] == 'pending') ...[const SizedBox(width: 8), OutlinedButton(onPressed: () => _cancel(r), child: const Text('Huỷ'))],
                ]),
              ),
          ]),
        if (s.features['jobs'] == true)
          hrPanel(context, title: 'Đang tìm việc?', icon: Icons.work_outline, children: [
            Text('Xem các công ty đang tuyển nhân viên, cộng tác viên trên NeoBusiness.', style: TextStyle(color: n.mut)),
            const SizedBox(height: 12),
            Align(alignment: Alignment.centerLeft, child: OutlinedButton(onPressed: widget.onJobs, child: const Text('Mở Tìm việc (Beta)'))),
          ]),
      ]);
    });
  }
}

/// Tạo công ty (mkCompanyDialog của web).
class _MakeCompany extends StatefulWidget {
  const _MakeCompany(this.s);
  final Store s;
  @override
  State<_MakeCompany> createState() => _MakeCompanyState();
}

class _MakeCompanyState extends State<_MakeCompany> {
  final _name = TextEditingController();
  String _pos = leadPositions.first;
  bool _busy = false;
  String? _err;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      await widget.s.api.post('/api/companies', {'name': _name.text, 'position': _pos});
      if (!mounted) return;
      hrToast(context, 'Đã tạo công ty ${_name.text.trim()}');
      Navigator.pop(context);
      await widget.s.refresh();
    } on ApiError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return AlertDialog(
      title: const Text('Tạo công ty'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(controller: _name, autofocus: true, maxLength: 80, decoration: const InputDecoration(labelText: 'Tên công ty', counterText: '')),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _pos,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Chức vụ của bạn'),
            items: [for (final k in leadPositions) DropdownMenuItem(value: k, child: Text(positions[k]!))],
            onChanged: (v) => setState(() => _pos = v ?? _pos),
          ),
          const SizedBox(height: 10),
          Text('Bạn là quản trị viên của công ty mới. Gói Miễn phí, tối đa 10 người.', style: TextStyle(color: n.mut, fontSize: 13)),
          if (_err != null) ...[const SizedBox(height: 8), Text(_err!, style: TextStyle(color: n.bad))],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
        FilledButton(onPressed: _busy ? null : _go, child: const Text('Tạo công ty')),
      ],
    );
  }
}

/// Gói cá nhân (renderPersonalPlan của web), đọc /api/public/info.
class _PlanTab extends StatefulWidget {
  const _PlanTab(this.s);
  final Store s;
  @override
  State<_PlanTab> createState() => _PlanTabState();
}

class _PlanTabState extends State<_PlanTab> {
  Map _plans = {};

  @override
  void initState() {
    super.initState();
    widget.s.api.get('/api/public/info').then((r) {
      if (mounted) setState(() => _plans = ((r as Map)['personalPlans'] ?? {}) as Map);
    }).catchError((_) {});
  }

  String _vnd(num v) {
    final s = v.round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
    return '$s đ';
  }

  Widget _card(String k, Map p) {
    final n = context.neo;
    final plus = k == 'plus';
    final price = (p['price'] ?? 0) as num;
    return Container(
      constraints: const BoxConstraints(maxWidth: 380),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: n.side, borderRadius: BorderRadius.circular(16), border: Border.all(color: plus ? n.acc : n.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(gradient: LinearGradient(colors: plus ? const [Color(0xFFD0313A), Color(0xFFF0A35E)] : const [Color(0xFF64748B), Color(0xFF94A3B8)])),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(plus ? Icons.auto_awesome : Icons.person_outline, color: Colors.white, size: 26),
              const Spacer(),
              Text(plus ? 'Sắp mở bán' : 'Đang dùng', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
            ]),
            const SizedBox(height: 10),
            Text('${p['name']}', style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
            Text(plus ? 'Quyền lợi dự kiến' : 'Miễn phí mãi mãi', style: const TextStyle(color: Colors.white70)),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text.rich(TextSpan(children: [
              TextSpan(text: price > 0 ? _vnd(price) : '0 đ', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
              if (price > 0) TextSpan(text: '/tháng', style: TextStyle(color: n.mut)),
            ])),
            const SizedBox(height: 10),
            for (final f in (p['features'] ?? []) as List)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.check, size: 16, color: n.good),
                  const SizedBox(width: 8),
                  Expanded(child: Text('$f')),
                ]),
              ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(onPressed: null, icon: Icon(plus ? Icons.schedule : Icons.check, size: 16), label: Text(plus ? 'Sắp mở bán' : 'Gói hiện tại')),
            ),
          ]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => _page([
    const Text('Gói cá nhân', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
    const SizedBox(height: 4),
    Text('Dành cho tài khoản cá nhân. Gói của công ty do công ty trả, không ảnh hưởng gói cá nhân.', style: TextStyle(color: context.neo.mut)),
    const SizedBox(height: 18),
    if (_plans.isEmpty) const Center(child: CircularProgressIndicator()),
    Wrap(spacing: 16, runSpacing: 16, children: [for (final e in _plans.entries) _card('${e.key}', e.value as Map)]),
  ]);
}
