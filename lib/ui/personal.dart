import 'dart:async';

import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart';
import 'daily_kit.dart' show Btn, BtnKind, WPanel, WChip, Fl, flInput, showWebModal, ModalBody, formActions;
import 'icons.dart';
import 'jobs.dart';
import 'login.dart';
import 'plan.dart' show PlanCard, CurBtn;
import 'platform.dart';
import 'scan.dart';
import 'settings.dart';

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
  final r = await showWebModal<Object>(context, builder: (_) => _JoinDialog(s, code, info, signedIn));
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
    final muted = TextStyle(color: n.mut, fontSize: 13);
    return ModalBody(
      title: 'Tham gia ${c['name'] ?? ''}',
      icon: 'users',
      children: [
        // .join-card: ảnh công ty 64 + tên 17/700, số thành viên, mô tả
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            coFace(widget.s, c, 64),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text('${c['name'] ?? ''}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  if (c['badge'] != null) VerifiedBadge(c, size: 16),
                ]),
                const SizedBox(height: 4),
                Text('${c['members'] ?? 0} thành viên${dept != null ? ' · mời vào phòng $dept' : ''}', style: TextStyle(color: n.mut)),
                if ('${c['description'] ?? ''}'.isNotEmpty) ...[const SizedBox(height: 8), Text('${c['description']}')],
              ]),
            ),
          ]),
        ),
        if (!active)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text('Link mời này đã hết hạn hoặc bị tắt. Xin Nhân sự công ty link mới.', style: TextStyle(color: n.bad, fontSize: 14, fontWeight: FontWeight.w600)),
          )
        else if (!widget.signedIn) ...[
          // chỉ có trong app: mở link mời khi chưa đăng nhập
          const SizedBox(height: 14),
          Text('Đăng nhập hoặc tạo tài khoản cá nhân, rồi gửi yêu cầu tham gia. Nhân sự công ty sẽ xem và duyệt.', style: muted),
          formActions([Btn('Tôi đã có tài khoản', onTap: () => Navigator.pop(context, false)), Btn.primary('Tạo tài khoản', onTap: () => Navigator.pop(context, true))]),
        ] else ...[
          const SizedBox(height: 14),
          webField(
            context,
            'Lời nhắn cho Nhân sự (không bắt buộc)',
            top: 0,
            TextField(
              controller: _note,
              maxLength: 300,
              style: const TextStyle(fontSize: 16),
              decoration: const InputDecoration(hintText: 'Ví dụ: Em là Lan, nhân viên kinh doanh mới', counterText: '', contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 10)),
            ),
          ),
          const SizedBox(height: 12),
          Text('Nhân sự công ty sẽ xem và duyệt. Được duyệt xong, công ty hiện trong app của bạn.', style: muted),
          if (_err != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_err!, style: TextStyle(color: n.bad, fontSize: 14, fontWeight: FontWeight.w600))),
          formActions([Btn('Huỷ', onTap: () => Navigator.pop(context)), Btn.primary('Gửi yêu cầu tham gia', onTap: _busy ? null : _send)]),
        ],
      ],
    );
  }
}

/// Điện thoại đã đăng nhập xác nhận cho máy tính đăng nhập bằng mã QR (pendingQrApprove của web).
/// Nhận link /ql/…, mã ghi dưới mã QR, hoặc nội dung quét bằng camera (điện thoại).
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
  final ok = await showWebModal<bool>(
    context,
    builder: (d) {
      final n = d.neo;
      return ModalBody(
        title: 'Đăng nhập trên thiết bị khác?',
        icon: 'qr',
        children: [
          const SizedBox(height: 14),
          // .ql-dev: ô thiết bị nền --card2
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              NeoIcon('globe', size: 28, color: n.tx),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${info['device']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text('Địa chỉ IP ${info['ip']} · ${hhmm(DateTime.fromMillisecondsSinceEpoch((info['at'] ?? 0) as int))}', style: TextStyle(color: n.mut, fontSize: 13)),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 12),
          Text.rich(TextSpan(children: [
            const TextSpan(text: 'Thiết bị này sẽ đăng nhập bằng tài khoản '),
            TextSpan(text: '${s.me['email'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
            const TextSpan(text: '. Chỉ đồng ý nếu chính bạn vừa mở trang đăng nhập trên máy đó.'),
          ])),
          formActions([
            Btn('Từ chối', kind: BtnKind.danger, onTap: () => Navigator.pop(d, false)),
            Btn.primary('Đồng ý', icon: 'check', onTap: () => Navigator.pop(d, true)),
          ]),
        ],
      );
    },
  );
  if (ok == null) return;
  try {
    await s.api.post('/api/qrlogin/${Uri.encodeComponent(id)}/approve', {'approve': ok});
    if (context.mounted) hrToast(context, ok ? 'Đã cho phép đăng nhập' : 'Đã từ chối');
  } on ApiError catch (e) {
    if (context.mounted) hrToast(context, e.message);
  }
}

/// Hộp nhập link / mã đăng nhập QR rồi xác nhận; điện thoại có thêm nút "Quét mã". (Chỉ có trong app.)
Future<void> askQrApprove(BuildContext context, Store s) async {
  final c = TextEditingController();
  final v = await showWebModal<String>(
    context,
    builder: (d) => ModalBody(
      title: 'Xác nhận đăng nhập bằng mã QR',
      icon: 'qr',
      children: [
        const SizedBox(height: 14),
        Fl('Link quét được hoặc mã ghi dưới mã QR', linkField(d, c, flInput(d, hint: 'https://…/ql/…'))),
        formActions([Btn('Huỷ', onTap: () => Navigator.pop(d)), Btn.primary('Tiếp tục', onTap: () => Navigator.pop(d, c.text))]),
      ],
    ),
  );
  c.dispose();
  if (v != null && v.trim().isNotEmpty && context.mounted) await approveQrLogin(context, s, v);
}

/// Chính sách quyền riêng tư (PRIVACY_HTML của web, hộp "Quyền riêng tư" với .privacy: chữ 14, dòng 1.6).
Future<void> showPrivacy(BuildContext context) => showWebModal(
  context,
  builder: (d) {
    final n = d.neo;
    const body = TextStyle(fontSize: 14, height: 1.6);
    Widget h(String t) => Padding(padding: const EdgeInsets.only(top: 18, bottom: 6), child: Text(t, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)));
    Widget p(String t) => Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(t, style: body));
    Widget li(String t) => Padding(
      padding: const EdgeInsets.only(left: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('•  ', style: body), Expanded(child: Text(t, style: body))]),
    );
    return ModalBody(
      title: 'Quyền riêng tư',
      icon: 'shield',
      children: [
        const SizedBox(height: 14),
        const Text('Chính sách quyền riêng tư', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, height: 1.3)),
        const SizedBox(height: 6),
        Text('Bản mẫu do NeoBusiness cung cấp. Công ty vận hành nền tảng nên rà soát cùng luật sư trước khi công bố chính thức.', style: body.copyWith(color: n.mut)),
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
      ],
    );
  },
);

/// Trang của tài khoản chưa thuộc công ty nào (renderPersonal của web, .pshell): Bắt đầu · Tìm việc · Gói cá nhân · Tài khoản.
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

  List<(String, String, String, bool)> get _tabs => _platOnly
      ? [('platform', 'Quản lý nền tảng', 'globe', false), ('account', 'Tài khoản', 'user', false)]
      : [
          ('start', 'Bắt đầu', 'home', false),
          if (s.features['jobs'] == true) ('jobs', 'Tìm việc', 'briefcase', true),
          if (s.features['plans'] == true) ('plan', 'Gói cá nhân', 'plan', false),
          ('account', 'Tài khoản', 'user', false),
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
    'jobs' => JobsPage(s, inShell: false),
    'plan' => _PlanTab(s),
    'account' => SettingsPage(s),
    'platform' => PlatformPage(s),
    _ => _StartTab(s, key: ValueKey(_startKey), onJoin: _join, onJobs: () => setState(() => _tab = 'jobs')),
  };

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tabs = _tabs;
    if (!tabs.any((t) => t.$1 == _tab)) _tab = tabs.first.$1;
    return LayoutBuilder(builder: (context, c) {
      final phone = c.maxWidth <= 760;
      // .pbrand: bex-icon 28 bo 8, "Neo" 800 + "Business" 500, cỡ 17
      final brand = Row(mainAxisSize: MainAxisSize.min, children: [
        ClipRRect(borderRadius: BorderRadius.circular(8), child: SvgPicture.asset('assets/brand/bex-icon.svg', width: 28, height: 28)),
        const SizedBox(width: 8),
        Flexible(
          child: Text.rich(
            const TextSpan(children: [TextSpan(text: 'Neo'), TextSpan(text: 'Business', style: TextStyle(fontWeight: FontWeight.w500))]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: n.tx),
          ),
        ),
      ]);
      final nav = Wrap(spacing: 4, runSpacing: 4, children: [
        for (final t in tabs) _PTab(t.$2, t.$3, beta: t.$4, on: _tab == t.$1, onTap: () => setState(() => _tab = t.$1)),
      ]);
      final btns = [
        // chỉ có trong app: điện thoại xác nhận cho máy tính đăng nhập bằng mã QR
        Btn(null, icon: 'qr', iconSize: 18, square: true, tip: 'Xác nhận đăng nhập bằng mã QR', onTap: () => askQrApprove(context, s)),
        SizedBox(width: phone ? 8 : 14),
        Btn(null, icon: dark ? 'sun' : 'moon', iconSize: 18, square: true, tip: 'Đổi chế độ sáng / tối', onTap: () => s.toggleTheme(dark)),
        SizedBox(width: phone ? 8 : 14),
        Btn('Đăng xuất', icon: 'logout', iconSize: 15, small: true, onTap: s.logout),
      ];
      // .ptop: nền --rail, viền dưới, đệm 10 clamp(12px, 3vw, 28px); hẹp thì các thẻ xuống dòng dưới
      final top = Container(
        padding: EdgeInsets.symmetric(horizontal: (c.maxWidth * .03).clamp(12, 28), vertical: 10),
        decoration: BoxDecoration(color: n.rail, border: Border(bottom: BorderSide(color: n.line))),
        child: phone
            ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [Expanded(child: brand), ...btns]),
                const SizedBox(height: 10),
                nav,
              ])
            : Row(children: [
                brand,
                const SizedBox(width: 14),
                Expanded(child: Align(alignment: Alignment.centerLeft, child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: nav))),
                const SizedBox(width: 14),
                ...btns,
              ]),
      );
      return Scaffold(body: SafeArea(child: Column(children: [top, Expanded(child: _body())])));
    });
  }
}

/// .ptab: cao 36, đệm 0 12, bo 10, biểu tượng 18, chữ 14/600 --mut; đang chọn nền đỏ 18% chữ --acct; rê chuột nền --card2.
class _PTab extends StatefulWidget {
  const _PTab(this.label, this.icon, {required this.on, required this.onTap, this.beta = false});
  final String label, icon;
  final bool on, beta;
  final VoidCallback onTap;
  @override
  State<_PTab> createState() => _PTabState();
}

class _PTabState extends State<_PTab> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final w = widget;
    final fg = w.on ? n.acct : _hover ? n.tx : n.mut;
    return Semantics(
      button: true,
      selected: w.on,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: w.onTap,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: w.on ? n.accSoft() : _hover ? n.card2 : Colors.transparent, borderRadius: BorderRadius.circular(10)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              NeoIcon(w.icon, size: 18, color: fg),
              const SizedBox(width: 6),
              Text(w.label, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: fg)),
              if (w.beta) const BetaTag(),
            ]),
          ),
        ),
      ),
    );
  }
}

/// .pmain .page-inner: rộng tối đa 1440 giữa trang, đệm 24 clamp(14px, 3vw, 28px) 40.
Widget _page(List<Widget> children, {double gap = 16}) => LayoutBuilder(
  builder: (context, c) {
    final x = (c.maxWidth * .03).clamp(14.0, 28.0);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(x, 24, x, 40),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1440),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (i, w) in children.indexed) ...[if (i > 0) SizedBox(height: gap), w],
          ]),
        ),
      ),
    );
  },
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
    final muted = TextStyle(color: n.mut, fontSize: 15, height: 1.35);
    const b = TextStyle(fontWeight: FontWeight.w700);
    const st = {'pending': ('Chờ duyệt', 'warn'), 'approved': ('Đã nhận', 'good'), 'rejected': ('Bị từ chối', 'bad'), 'cancelled': ('Đã huỷ', '')};
    final join = WPanel(title: 'Tham gia công ty', icon: 'users', titleGap: 4, children: [
      Text.rich(
        const TextSpan(children: [
          TextSpan(text: 'Nhân sự công ty gửi cho bạn '),
          TextSpan(text: 'link', style: b),
          TextSpan(text: ' hoặc '),
          TextSpan(text: 'mã QR', style: b),
          TextSpan(text: '. Mở link (hoặc quét mã) là xong; nếu được gửi chữ thì dán vào đây.'),
        ]),
        style: muted,
      ),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: TextField(
            controller: _code,
            style: const TextStyle(fontSize: 16),
            decoration: const InputDecoration(hintText: 'Dán link mời, ví dụ https://bexbusiness.xyz/join/Ab3dE9', contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 10)),
            onSubmitted: (_) => _go(),
          ),
        ),
        const SizedBox(width: 8),
        Btn.primary('Tiếp tục', onTap: _go),
      ]),
    ]);
    final mk = WPanel(title: 'Lập công ty của bạn', icon: 'building', titleGap: 4, children: [
      Text('Bạn là chủ doanh nghiệp? Tạo công ty rồi gửi link mời cho nhân viên.', style: muted),
      const SizedBox(height: 12),
      Align(alignment: Alignment.centerLeft, child: Btn('Tạo công ty', icon: 'plus', onTap: () => showWebModal(context, builder: (_) => _MakeCompany(s)))),
    ]);
    return LayoutBuilder(builder: (context, c) {
      final two = c.maxWidth > 820;
      return _page([
        // .phello
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Chào ${s.me['name'] ?? ''}!', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700, height: 1.2)),
          const SizedBox(height: 4),
          Text.rich(
            TextSpan(children: [
              const TextSpan(text: 'Bạn đang dùng '),
              const TextSpan(text: 'tài khoản cá nhân', style: b),
              TextSpan(text: '. Vào công ty bằng link mời${biz ? ', hoặc lập công ty của riêng bạn' : ''}.'),
            ]),
            style: muted,
          ),
        ]),
        // .pgrid: hai cột bằng nhau (≤820px: một cột)
        if (two)
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(child: join), const SizedBox(width: 16), Expanded(child: biz ? mk : const SizedBox())]),
          )
        else ...[join, if (biz) mk],
        if (_reqs.isNotEmpty)
          WPanel(title: 'Yêu cầu tham gia của bạn', titleGap: 4, children: [
            for (final (i, r) in _reqs.indexed)
              // .jrow: đệm 10 0, gạch ngăn giữa các dòng
              Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(border: i > 0 ? Border(top: BorderSide(color: n.line)) : null),
                child: Row(children: [
                  coFace(s, (r['company'] ?? {}) as Map, 36),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${(r['company'] as Map?)?['name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text('Gửi ${hrWhen((r['createdAt'] ?? 0) as int)}${'${r['decideNote'] ?? ''}'.isNotEmpty ? ' · ${r['decideNote']}' : ''}', style: TextStyle(color: n.mut, fontSize: 13)),
                    ]),
                  ),
                  const SizedBox(width: 12),
                  WChip(st[r['status']]?.$1 ?? '${r['status']}', tone: st[r['status']]?.$2),
                  if (r['status'] == 'pending') ...[const SizedBox(width: 12), Btn('Huỷ', small: true, onTap: () => _cancel(r))],
                ]),
              ),
          ]),
        if (s.features['jobs'] == true)
          WPanel(title: 'Đang tìm việc?', icon: 'briefcase', titleGap: 4, children: [
            Text('Xem các công ty đang tuyển nhân viên, cộng tác viên trên NeoBusiness.', style: muted),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                onPressed: widget.onJobs,
                child: const Row(mainAxisSize: MainAxisSize.min, children: [Text('Mở Tìm việc'), BetaTag()]),
              ),
            ),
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
    return ModalBody(
      title: 'Tạo công ty',
      icon: 'building',
      children: [
        webField(
          context,
          'Tên công ty',
          TextField(
            controller: _name,
            autofocus: true,
            maxLength: 80,
            style: const TextStyle(fontSize: 16),
            decoration: const InputDecoration(counterText: '', contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 10)),
          ),
        ),
        webField(
          context,
          'Chức vụ của bạn',
          top: 12,
          DropdownButtonFormField<String>(
            initialValue: _pos,
            isExpanded: true,
            style: TextStyle(fontSize: 16, color: n.tx, fontFamily: 'BeVietnamPro'),
            icon: NeoIcon('chevD', size: 16, color: n.mut),
            decoration: const InputDecoration(contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 11)),
            items: [for (final k in leadPositions) DropdownMenuItem(value: k, child: Text(positions[k]!))],
            onChanged: (v) => setState(() => _pos = v ?? _pos),
          ),
        ),
        const SizedBox(height: 12),
        Text('Bạn là quản trị viên của công ty mới. Gói Miễn phí, tối đa 10 người.', style: TextStyle(color: n.mut, fontSize: 13)),
        if (_err != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_err!, style: TextStyle(color: n.bad, fontSize: 14, fontWeight: FontWeight.w600))),
        const SizedBox(height: 12),
        Btn.primary('Tạo công ty', block: true, onTap: _busy ? null : _go),
      ],
    );
  }
}

/// Gói cá nhân (renderPersonalPlan của web: .plans2.pplans, thẻ .pcard), đọc /api/public/info.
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

  @override
  Widget build(BuildContext context) => _page(gap: 0, [
    // h1 mặc định (30px) cách 4 + gap 18; p cách 18 + gap 18
    const Text('Gói cá nhân', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, height: 1.15)),
    const SizedBox(height: 22),
    Text('Dành cho tài khoản cá nhân. Gói của công ty do công ty trả, không ảnh hưởng gói cá nhân.', style: TextStyle(color: context.neo.mut, fontSize: 15)),
    const SizedBox(height: 36),
    // grid-template-columns: repeat(auto-fill, minmax(260px, 320px)), cách 16
    LayoutBuilder(builder: (context, c) {
      final cols = ((c.maxWidth + 16) / (260 + 16)).floor().clamp(1, 99);
      final w = ((c.maxWidth - 16 * (cols - 1)) / cols).clamp(0.0, 320.0);
      return Wrap(spacing: 16, runSpacing: 16, children: [
        for (final e in _plans.entries)
          SizedBox(
            width: c.maxWidth < 260 ? c.maxWidth : w,
            child: IntrinsicHeight(
              child: PlanCard(
              name: '${(e.value as Map)['name']}',
              icon: e.key == 'plus' ? 'sparkle' : 'user',
              tag: e.key == 'plus' ? 'Sắp mở bán' : 'Đang dùng',
              limit: e.key == 'plus' ? 'Quyền lợi dự kiến' : 'Miễn phí mãi mãi',
              colors: e.key == 'plus' ? const (Color(0xFFD0313A), Color(0xFFF0A35E)) : const (Color(0xFF64748B), Color(0xFF94A3B8)),
              price: ((e.value as Map)['price'] ?? 0) as num,
              features: [for (final f in ((e.value as Map)['features'] ?? []) as List) '$f'],
              footer: e.key == 'plus' ? const CurBtn('Sắp mở bán', soon: true) : const CurBtn('Gói hiện tại'),
              ),
            ),
          ),
      ]);
    }),
  ]);
}
