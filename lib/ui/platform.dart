import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart' show Ib, VerifiedBadge;
import 'company_settings.dart' show adminToast;
import 'daily_kit.dart' show TopBar, Btn, BtnKind, WPanel, WChip, Fl, flInput, flText, showWebModal, ModalBody, formActions, warnOf;
import 'icons.dart';
import 'jobs.dart' show hrDate, hrWhen;
import 'login.dart' show webField;
import 'requests.dart' show vnd;
import 'settings.dart';

const _utag = {'new': 'Mới', 'improve': 'Cải tiến', 'fix': 'Sửa lỗi'};
const _planKeys = ['starter', 'business', 'premium'];

/// Mục "Quản lý nền tảng" (view platform của web) cho chủ nền tảng: tài khoản quản trị, thống kê, duyệt xác minh,
/// gói của các công ty, mục "Có gì mới?", đơn thanh toán chờ xác nhận và cài đặt nền tảng.
/// Máy chủ bắt tài khoản chủ nền tảng bật xác thực 2 lớp; chưa bật thì trang chỉ hiện lời nhắc và nút mở Bảo mật.
class PlatformPage extends StatefulWidget {
  const PlatformPage(this.store, {super.key});
  final Store store;
  @override
  State<PlatformPage> createState() => _PlatformPageState();
}

class _PlatformPageState extends State<PlatformPage> {
  Store get s => widget.store;
  List<Map>? _admins;
  Map? _co, _stats, _bill;
  List<Map> _updates = [];
  String? _err;
  bool _need2fa = false, _busy = false;
  final _sure = <String>{};
  // ô nhập của từng yêu cầu xác minh và gói đang chọn của từng công ty
  final _vBadge = <int, String>{}, _plan = <int, String>{};
  final _vNote = <int, TextEditingController>{};
  // "Có gì mới?"
  final _uv = TextEditingController(), _ut = TextEditingController(), _ub = TextEditingController();
  String _utagSel = 'new';
  // cài đặt nền tảng
  final _f = <String, TextEditingController>{};
  final _sw = <String, bool>{};
  String _bin = '970436';
  String? _backupLine;

  TextEditingController _c(String k) => _f[k] ??= TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [..._f.values, ..._vNote.values, _uv, _ut, _ub]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final a = await s.api.get('/api/platform/admins').catchError((_) => null);
      if (a is Map) _admins = (a['admins'] as List).cast<Map>();
      final co = await s.api.get('/api/platform/companies') as Map;
      final res = await Future.wait([
        s.api.get('/api/platform/stats').catchError((_) => null),
        s.api.get('/api/platform/billing'),
        s.api.get('/api/updates').catchError((_) => null),
      ]);
      if (!mounted) return;
      _co = co;
      _stats = res[0] as Map?;
      _bill = res[1] as Map;
      _updates = res[2] is Map ? ((res[2] as Map)['updates'] as List).cast<Map>() : [];
      _fillSettings();
      setState(() {
        _need2fa = false;
        _err = null;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _need2fa = e.message.contains('2 lớp');
        _err = e.message;
      });
    }
  }

  void _fillSettings() {
    final st = _bill!['settings'] as Map;
    final feat = (st['features'] ?? {}) as Map, smtp = (st['smtp'] ?? {}) as Map, bank = (st['bank'] ?? {}) as Map, prices = (st['prices'] ?? {}) as Map;
    _c('siteUrl').text = '${st['siteUrl'] ?? ''}';
    _c('windowsUrl').text = '${st['windowsUrl'] ?? ''}';
    _c('turnKey').text = '${(st['turn'] as Map?)?['keyId'] ?? ''}';
    _c('turnToken').clear();
    _c('backupDir').text = '${(st['backup'] as Map?)?['dir'] ?? ''}';
    _c('account').text = '${bank['account'] ?? ''}';
    _c('bname').text = '${bank['name'] ?? ''}';
    for (final k in _planKeys) {
      _c('p_$k').text = '${prices[k] ?? ''}';
    }
    _c('host').text = '${smtp['host'] ?? ''}';
    _c('port').text = '${smtp['port'] ?? 587}';
    _c('user').text = '${smtp['user'] ?? ''}';
    _c('pass').clear();
    _c('from').text = '${smtp['from'] ?? ''}';
    _bin = '${bank['bin'] ?? '970436'}';
    _sw
      ..['landing'] = st['landing'] == true
      ..['demoEnabled'] = st['demoEnabled'] == true
      ..['signupBusiness'] = st['signupBusiness'] == true
      ..['featAttendance'] = feat['attendance'] == true
      ..['featMoney'] = feat['money'] == true
      ..['featJobs'] = feat['jobs'] == true
      ..['featPlans'] = feat['plans'] == true;
    _backupLine = null;
  }

  Future<bool> _run(Future<void> Function() f, [String? ok, bool reload = true]) async {
    setState(() => _busy = true);
    final done = await tryApi(context, f, ok);
    if (done && reload) await _load();
    if (mounted) setState(() => _busy = false);
    return done;
  }

  /// Bấm lần đầu đổi chữ thành "Bấm lần nữa để xác nhận", lần hai mới gửi (như data-sure của web).
  Future<void> _twice(String key, Future<void> Function() f, String ok) async {
    if (_sure.add(key)) return setState(() {});
    _sure.remove(key);
    await _run(f, ok);
  }

  Future<void> _open2fa() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Bảo mật')),
          body: SettingsPage(s, initialTab: 'security'),
        ),
      ),
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Column(children: [
      TopBar(s, 'Quản lý nền tảng', sub: 'Các công ty trên NeoBusiness: gói, yêu cầu xác minh và tích'),
      Expanded(
        child: LayoutBuilder(builder: (context, c) {
          final wide = c.maxWidth >= 760;
          const gap = SizedBox(height: 18);
          return AbsorbPointer(
            absorbing: _busy,
            child: SingleChildScrollView(
              padding: pageInsets(context, s),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1760),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (_need2fa) ...[
                      WPanel(title: 'Bật xác thực 2 lớp trước', icon: 'shield', titleGap: 4, children: [
                        Text(
                          'Quản lý nền tảng điều khiển mọi công ty trên NeoBusiness, nên tài khoản dùng nó phải có xác thực 2 lớp (mã 6 số trên điện thoại khi đăng nhập).',
                          style: TextStyle(color: n.mut),
                        ),
                        const SizedBox(height: 12),
                        Align(alignment: Alignment.centerLeft, child: Btn.primary('Bật ở Cài đặt → Bảo mật', icon: 'shield', onTap: _open2fa)),
                      ]),
                      if (_admins != null) ...[gap, _adminPanel(n)],
                    ] else if (_err != null) ...[
                      Text(_err!, style: TextStyle(color: n.bad, fontSize: 14, fontWeight: FontWeight.w600)),
                      if (_admins != null) ...[gap, _adminPanel(n)],
                    ] else if (_co == null)
                      Text('Đang tải…', style: TextStyle(color: n.mut))
                    else ...[
                      if (_admins != null) ...[_adminPanel(n), gap],
                      if (_stats != null) ...[_statsPanel(n, _stats!), gap],
                      ..._requests(n),
                      _companies(n, wide),
                      gap,
                      _updatesPanel(n),
                      gap,
                      _orders(n),
                      gap,
                      _settings(n),
                    ],
                  ]),
                ),
              ),
            ),
          );
        }),
      ),
    ]);
  }

  // ---- tài khoản quản trị nền tảng (platformAdminPanel; .warn-panel khi tài khoản còn thuộc công ty)
  Widget _adminPanel(Neo n) {
    final mixed = s.companies.isNotEmpty;
    final warn = warnOf(context);
    return WPanel(
      // .row có xuống dòng: tiêu đề bên trái, nút bên phải (hẹp thì nút xuống dưới)
      titleWidget: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 10,
        children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            NeoIcon('shield', size: 18, color: n.tx),
            const SizedBox(width: 8),
            const Flexible(child: Text('Tài khoản quản trị nền tảng', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, height: 1.3))),
          ]),
          Btn(
            mixed ? 'Tách tài khoản quản trị riêng' : 'Thêm người quản trị',
            icon: 'plus',
            kind: mixed ? BtnKind.primary : BtnKind.normal,
            onTap: () => showWebModal(context, builder: (_) => _TransferDialog(s, mixed: mixed)).then((_) => _load()),
          ),
        ],
      ),
      titleGap: 0,
      background: mixed ? Neo.mix(warn, .07, n.card) : null,
      children: [
        if (mixed)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text.rich(TextSpan(children: [
              const TextSpan(text: 'Tài khoản bạn đang dùng vừa quản trị cả nền tảng, vừa là thành viên công ty '),
              TextSpan(text: s.companies.map((c) => c['name']).join(', '), style: const TextStyle(fontWeight: FontWeight.w700)),
              const TextSpan(text: '. Nên tạo một tài khoản riêng chỉ để quản trị nền tảng (không thuộc công ty nào, có xác thực 2 lớp), rồi bỏ quyền nền tảng ở tài khoản này.'),
            ])),
          ),
        const SizedBox(height: 8),
        for (final (i, u) in _admins!.indexed)
          // .jrow
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(border: i > 0 ? Border(top: BorderSide(color: n.line)) : null),
            child: Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              // .jt: flex 1, tối thiểu 180 → chip xuống dòng khi hẹp
              LayoutBuilder(builder: (context, c) {
                final w = (c.maxWidth - 2 * 12 - 300).clamp(180.0, c.maxWidth);
                return SizedBox(
                  width: w,
                  child: Row(children: [
                    Container(width: 34, height: 34, alignment: Alignment.center, decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(10)), child: NeoIcon('user', size: 18, color: n.acct)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${u['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 2),
                        Text('${u['email']}', overflow: TextOverflow.ellipsis, style: TextStyle(color: n.mut, fontSize: 12.5)),
                      ]),
                    ),
                  ]),
                );
              }),
              (u['companies'] ?? 0) as int > 0 ? WChip('Thuộc ${u['companies']} công ty', tone: 'warn') : const WChip('Chỉ quản trị'),
              u['twoFactor'] == true ? const WChip('Xác thực 2 lớp', tone: 'good', icon: 'check') : const WChip('Chưa có xác thực 2 lớp', tone: 'bad'),
            ]),
          ),
      ],
    );
  }

  // ---- tổng quan (platformStats): ô .ps-t (tối thiểu 210), cột .ps-bars
  Widget _statsPanel(Neo n, Map st) {
    final days = (st['days'] as List).cast<Map>();
    final max = days.fold<int>(1, (a, x) => (x['users'] as int) > a ? x['users'] as int : a);
    final up = (st['uptime'] as int) > 86400 ? '${(st['uptime'] as int) ~/ 86400} ngày' : '${(st['uptime'] as int) ~/ 3600} giờ';
    final plans = (st['plans'] as Map).entries.map((e) => '${(st['planNames'] as Map)[e.key] ?? e.key} ${e.value}').join(', ');
    Widget tile(Object v, String l, String sub) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('$v', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()], height: 1.2)),
        const SizedBox(height: 2),
        Text(l, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 2),
        Text(sub, style: TextStyle(color: n.mut, fontSize: 12.5, height: 1.35)),
      ]),
    );
    String dm(String d) => '${d.substring(8)}/${d.substring(5, 7)}';
    final tiles = [
      tile(st['users'], 'Người dùng', '+${st['new7']} tuần này · +${st['new30']} 30 ngày'),
      tile(st['online'], 'Đang trực tuyến', '${st['active7']} người đăng nhập trong 7 ngày'),
      tile(st['companies'], 'Công ty', '${st['verified']} đã xác minh · $plans'),
      tile(st['noCompany'], 'Chưa vào công ty nào', '${st['personal']} tài khoản cá nhân · ${st['business']} doanh nghiệp'),
      tile(st['msgs1'], 'Tin nhắn 24 giờ', '${st['msgs7']} trong 7 ngày'),
      tile(st['jobsOpen'], 'Tin tuyển đang mở', '${st['applications7']} hồ sơ tuần này · ${st['joinsPending']} người chờ duyệt vào công ty'),
    ];
    return WPanel(
      titleWidget: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, runSpacing: 4, children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          NeoIcon('chart', size: 18, color: n.tx),
          const SizedBox(width: 8),
          const Flexible(child: Text('Tổng quan nền tảng', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, height: 1.3))),
        ]),
        Text('Máy chủ ${st['version']} · chạy liên tục $up', style: TextStyle(color: n.faint, fontSize: 13)),
      ]),
      titleGap: 0,
      children: [
        const SizedBox(height: 14),
        LayoutBuilder(builder: (context, c) {
          final cols = ((c.maxWidth + 10) / 220).floor().clamp(1, 99);
          final w = (c.maxWidth - 10 * (cols - 1)) / cols;
          return Column(children: [
            for (var i = 0; i < tiles.length; i += cols) ...[
              if (i > 0) const SizedBox(height: 10),
              IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (var j = i; j < i + cols && j < tiles.length; j++) ...[if (j > i) const SizedBox(width: 10), SizedBox(width: w, child: tiles[j])],
                ]),
              ),
            ],
          ]);
        }),
        subH(context, 'Người đăng ký mới, 30 ngày', top: 16),
        Semantics(
          label: 'Người đăng ký mới theo ngày trong 30 ngày qua',
          child: Container(
            height: 90,
            margin: const EdgeInsets.only(top: 2),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (final (i, x) in days.indexed) ...[
                if (i > 0) const SizedBox(width: 3),
                Expanded(
                  child: Tooltip(
                    message: '${dm('${x['day']}')}: ${x['users']} người, ${x['companies']} công ty',
                    child: Container(
                      height: (90 * (x['users'] as int) / max).clamp(2, 90),
                      decoration: BoxDecoration(color: n.acc.withValues(alpha: .85), borderRadius: const BorderRadius.vertical(top: Radius.circular(4))),
                    ),
                  ),
                ),
              ],
            ]),
          ),
        ),
        const SizedBox(height: 4),
        Row(children: [
          Text(days.isEmpty ? '' : dm('${days.first['day']}'), style: TextStyle(color: n.faint, fontSize: 12)),
          const Spacer(),
          Text('Hôm nay', style: TextStyle(color: n.faint, fontSize: 12)),
        ]),
        const SizedBox(height: 10),
        Text.rich(
          TextSpan(children: [
            const TextSpan(text: 'Theo dõi máy chủ còn sống: thêm địa chỉ '),
            TextSpan(text: '/api/health', style: TextStyle(fontFamily: 'monospace', color: n.tx)),
            const TextSpan(text: ' vào UptimeRobot (miễn phí), kiểu HTTP(s), 5 phút một lần.'),
          ]),
          style: TextStyle(color: n.mut, fontSize: 13),
        ),
      ],
    );
  }

  // ---- yêu cầu xác minh đang chờ
  List<Widget> _requests(Neo n) {
    final cos = (_co!['companies'] as List).cast<Map>();
    final plans = _co!['plans'] as Map, badges = _co!['badges'] as Map;
    final pending = cos.where((c) => c['verifyStatus'] == 'pending').toList();
    if (pending.isEmpty) {
      return [
        WPanel(title: 'Yêu cầu xác minh', titleGap: 4, children: [Text('Không có yêu cầu nào đang chờ.', style: TextStyle(color: n.mut))]),
        const SizedBox(height: 18),
      ];
    }
    return [
      for (final c in pending) ...[
        Builder(builder: (context) {
          final id = c['id'] as int;
          final r = (c['request'] ?? {}) as Map;
          final allowed = ((plans[c['plan']] as Map)['badges'] as List).cast<String>();
          final badge = _vBadge[id] ?? (allowed.contains(r['badge']) ? r['badge'] as String : allowed.firstOrNull);
          final note = _vNote[id] ??= TextEditingController();
          // table: ô trái --mut, gạch dưới từng dòng
          Widget row(String k, Widget v) => Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: n.line))),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 160, child: Text(k, style: TextStyle(color: n.mut, fontSize: 14))),
              Expanded(child: DefaultTextStyle.merge(style: const TextStyle(fontSize: 14), child: v)),
            ]),
          );
          Future<void> decide(String verify) => _run(() => s.api.post('/api/platform/companies/$id', {'verify': verify, 'badge': badge, 'note': note.text.trim()}), 'Đã cập nhật');
          return WPanel(
            titleWidget: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('${c['name']}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const WChip('Chờ duyệt', tone: 'warn'),
            ]),
            titleGap: 4,
            children: [
              row('Tên đăng ký', SelectableText('${r['legalName'] ?? ''}')),
              row('Mã số thuế', SelectableText.rich(TextSpan(children: [
                TextSpan(text: '${r['taxCode'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                const TextSpan(text: ' · tra cứu tại '),
                TextSpan(text: 'dangkykinhdoanh.gov.vn', style: TextStyle(color: n.acct)),
                const TextSpan(text: ' và '),
                TextSpan(text: 'tracuunnt.gdt.gov.vn', style: TextStyle(color: n.acct)),
              ]))),
              row('Đại diện pháp luật', SelectableText('${r['legalRep'] ?? ''}')),
              row('Liên hệ', SelectableText('${r['contactEmail'] ?? ''} · ${r['phone'] ?? ''} · ${r['website'] ?? ''}')),
              row('Gói hiện tại', Text('${c['planName'] ?? ''}')),
              row('Xin loại tích', Row(children: [VerifiedBadge({'badge': r['badge'], 'badgeName': badges[r['badge']]}, size: 18), const SizedBox(width: 6), Flexible(child: Text('${badges[r['badge']] ?? ''}'))])),
              row('Ghi chú', Text('${r['note'] ?? ''}')),
              row('Người gửi', Text('${r['by'] ?? ''} · ${r['at'] is int ? hrWhen(r['at'] as int) : ''}')),
              const SizedBox(height: 12),
              Text(
                'Chỉ duyệt khi: mã số thuế đang hoạt động, tên khớp đăng ký kinh doanh, người gửi là người đại diện hoặc có giấy uỷ quyền. Tích Đỏ chỉ cấp cho cơ quan nhà nước có văn bản xác nhận.',
                style: TextStyle(color: n.mut),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: webFormRow([
                  webField(context, 'Cấp tích', top: 10, webSelect<String?>(context, badge, [for (final k in allowed) (k, '${badges[k]}')], (v) => setState(() => _vBadge[id] = v!))),
                  webField(context, 'Ghi chú (bắt buộc khi từ chối)', top: 10, webInput(note)),
                ], Row(mainAxisSize: MainAxisSize.min, children: [
                  Btn.primary('Duyệt', height: 44, onTap: () => decide('approve')),
                  const SizedBox(width: 12),
                  Btn('Từ chối', kind: BtnKind.danger, height: 44, onTap: () => decide('reject')),
                ])),
              ),
            ],
          );
        }),
        const SizedBox(height: 18),
      ],
    ];
  }

  // ---- tất cả công ty: bảng, đổi gói, thu hồi tích
  Widget _companies(Neo n, bool wide) {
    final cos = (_co!['companies'] as List).cast<Map>();
    final plans = _co!['plans'] as Map;
    const vs = {'none': 'Chưa xác minh', 'pending': 'Đang chờ duyệt', 'verified': 'Đã xác minh', 'rejected': 'Bị từ chối'};
    final th = TextStyle(fontSize: 12, color: n.faint, fontWeight: FontWeight.w600);
    Widget cell(Widget w, {int flex = 1, EdgeInsets pad = const EdgeInsets.all(10)}) => Expanded(flex: flex, child: Padding(padding: pad, child: w));
    // td select: cao 34, bo 8
    Widget planSel(int id, String plan) => Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(color: n.bg, borderRadius: BorderRadius.circular(8), border: Border.all(color: n.line)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: plan,
          isExpanded: true,
          isDense: true,
          dropdownColor: n.card,
          icon: NeoIcon('chevD', size: 14, color: n.tx),
          style: TextStyle(fontSize: 14, color: n.tx, fontFamily: 'BeVietnamPro'),
          items: [for (final e in plans.entries) DropdownMenuItem(value: '${e.key}', child: Text('${(e.value as Map)['name']}'))],
          onChanged: (v) => setState(() => _plan[id] = v!),
        ),
      ),
    );
    Widget acts(int id, String plan, Map c) => Wrap(spacing: 4, runSpacing: 4, children: [
      Btn('Lưu gói', onTap: () => _run(() => s.api.post('/api/platform/companies/$id', {'plan': plan}), 'Đã cập nhật')),
      if (c['verifyStatus'] == 'verified')
        Btn(
          _sure.contains('revoke$id') ? 'Bấm lần nữa để thu hồi' : 'Thu hồi tích',
          kind: BtnKind.danger,
          onTap: () => _twice('revoke$id', () => s.api.post('/api/platform/companies/$id', {'verify': 'revoke', 'note': 'Thu hồi bởi chủ nền tảng'}), 'Đã cập nhật'),
        ),
    ]);
    Widget name(Map c) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Flexible(child: Text('${c['name']}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14))),
        if (c['badge'] != null) ...[const SizedBox(width: 6), VerifiedBadge(c, size: 16)],
      ]),
      Text('Tạo ${hrDate(c['createdAt'] as int)}', style: TextStyle(color: n.faint, fontSize: 12)),
    ]);
    final line = BoxDecoration(border: Border(bottom: BorderSide(color: n.line)));
    return WPanel(title: 'Tất cả công ty (${cos.length})', titleGap: 4, children: [
      if (wide)
        Container(
          decoration: line,
          child: Row(children: [
            cell(Text('Công ty', style: th), flex: 10, pad: const EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
            cell(Text('Người', style: th), flex: 5, pad: const EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
            cell(Text('Gói', style: th), flex: 14, pad: const EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
            cell(Text('Xác minh', style: th), flex: 11, pad: const EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
            cell(const SizedBox(), flex: 9, pad: const EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
          ]),
        ),
      for (final c in cos)
        Builder(builder: (context) {
          final id = c['id'] as int;
          final plan = _plan[id] ?? c['plan'] as String;
          final ver = '${vs[c['verifyStatus']] ?? c['verifyStatus']}${c['badgeName'] != null ? ' · ${c['badgeName']}' : ''}';
          if (!wide) {
            return Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: line,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                name(c),
                const SizedBox(height: 4),
                Text('${c['members']} người · $ver', style: TextStyle(color: n.mut, fontSize: 13)),
                const SizedBox(height: 8),
                Row(children: [SizedBox(width: 160, child: planSel(id, plan)), const SizedBox(width: 8), Expanded(child: acts(id, plan, c))]),
              ]),
            );
          }
          return Container(
            decoration: line,
            child: Row(children: [
              cell(name(c), flex: 10),
              cell(Text('${c['members']}', style: const TextStyle(fontSize: 14)), flex: 5),
              cell(planSel(id, plan), flex: 14),
              cell(Text(ver, style: const TextStyle(fontSize: 14)), flex: 11),
              cell(acts(id, plan, c), flex: 9),
            ]),
          );
        }),
    ]);
  }

  // ---- "Có gì mới?" (form .mform + danh sách .upd)
  Widget _updatesPanel(Neo n) {
    final warn = warnOf(context);
    const tags = {'new': 'acc', 'improve': 'good', 'fix': 'warn'};
    Color tc(String? t) => switch (tags[t]) { 'good' => n.good, 'warn' => warn, _ => n.acc };
    return WPanel(title: 'Đăng mục "Có gì mới?"', icon: 'sparkle', titleGap: 4, children: [
      Text('Hiện trên Trang chủ của mọi công ty. Dùng để báo tính năng mới, cải tiến, sửa lỗi.', style: TextStyle(color: n.mut)),
      webFormRow([
        webField(context, 'Phiên bản', top: 12, webInput(_uv, max: 20, hint: 'v0.6')),
        webField(context, 'Loại', top: 12, webSelect<String>(context, _utagSel, [for (final e in _utag.entries) (e.key, e.value)], (v) => setState(() => _utagSel = v!))),
      ], null),
      webField(context, 'Tiêu đề', top: 12, webInput(_ut, max: 120)),
      webField(context, 'Nội dung', top: 12, webInput(_ub, max: 3000, lines: 3)),
      const SizedBox(height: 14),
      Align(
        alignment: Alignment.centerLeft,
        child: Btn.primary('Đăng cập nhật', onTap: () async {
          if (_ut.text.trim().isEmpty || _ub.text.trim().isEmpty) return adminToast(context, 'Nhập tiêu đề và nội dung');
          if (await _run(() => s.api.post('/api/platform/updates', {'version': _uv.text.trim(), 'tag': _utagSel, 'title': _ut.text.trim(), 'body': _ub.text.trim()}), 'Đã đăng cập nhật')) {
            _uv.clear();
            _ut.clear();
            _ub.clear();
          }
        }),
      ),
      const SizedBox(height: 18),
      for (final (i, u) in _updates.indexed)
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // .upd-dot + đường nối giữa các mục
            SizedBox(
              width: 12,
              child: Stack(children: [
                if (i < _updates.length - 1) Positioned(left: 5, top: 16, bottom: 0, child: Container(width: 2, color: n.line)),
                Positioned(
                  top: 4,
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [n.acc, const Color(0xFFA35BF0)]),
                      boxShadow: [BoxShadow(color: n.acc.withValues(alpha: .18), spreadRadius: 4)],
                    ),
                  ),
                ),
              ]),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    if ('${u['version'] ?? ''}'.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(8)),
                        child: Text('${u['version']}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                      ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(color: tc(u['tag'] as String?).withValues(alpha: .15), borderRadius: BorderRadius.circular(8)),
                      child: Text(_utag[u['tag']] ?? '${u['tag']}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: tc(u['tag'] as String?))),
                    ),
                    if (u['at'] is int) Text(hrDate(u['at'] as int), style: TextStyle(color: n.faint, fontSize: 12)),
                  ]),
                  const SizedBox(height: 2),
                  Text('${u['title']}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text('${u['body'] ?? ''}', style: TextStyle(fontSize: 14, color: n.mut, height: 1.5)),
                ]),
              ),
            ),
            const SizedBox(width: 8),
            Align(alignment: Alignment.topCenter, child: Ib('trash', iconSize: 16, color: n.bad, tip: 'Xoá', onTap: () => _run(() => s.api.post('/api/platform/updates/${u['id']}/delete')))),
          ]),
        ),
    ]);
  }

  // ---- đơn thanh toán chờ xác nhận (.pay)
  Widget _orders(Neo n) {
    final pend = ((_bill!['orders'] ?? []) as List).cast<Map>().where((o) => o['status'] == 'pending').toList();
    final warn = warnOf(context);
    return WPanel(title: 'Đơn thanh toán chờ xác nhận · ${pend.length}', icon: 'plan', titleGap: 4, children: [
      if (pend.isEmpty) Text('Không có đơn nào chờ.', style: TextStyle(color: n.mut)),
      for (final o in pend)
        Container(
          margin: const EdgeInsets.only(bottom: 4),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(10)),
          child: LayoutBuilder(builder: (context, c) {
            final info = Text.rich(
              TextSpan(children: [
                TextSpan(text: 'Chờ  ', style: TextStyle(color: warn, fontWeight: FontWeight.w600)),
                TextSpan(text: '${o['company']}', style: const TextStyle(fontWeight: FontWeight.w700)),
                TextSpan(text: ' · ${o['planName']} ${o['months']} tháng · '),
                TextSpan(text: vnd(o['amount'] as num), style: const TextStyle(fontWeight: FontWeight.w700)),
                const TextSpan(text: ' · nội dung '),
                TextSpan(text: '${o['code']}', style: TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700, color: n.acct)),
                TextSpan(text: ' · ${hrWhen(o['at'] as int)}'),
              ]),
              style: const TextStyle(fontSize: 13),
            );
            final btns = Wrap(spacing: 8, runSpacing: 8, children: [
              Btn(
                _sure.contains('ok${o['id']}') ? 'Bấm lần nữa để xác nhận' : 'Đã nhận tiền',
                icon: 'check',
                iconSize: 14,
                small: true,
                kind: BtnKind.good,
                onTap: () => _twice('ok${o['id']}', () => s.api.post('/api/platform/billing/orders/${o['id']}/confirm', {}), 'Đã kích hoạt gói'),
              ),
              Btn(
                _sure.contains('no${o['id']}') ? 'Bấm lần nữa để xác nhận' : 'Chưa nhận',
                small: true,
                onTap: () => _twice('no${o['id']}', () => s.api.post('/api/platform/billing/orders/${o['id']}/reject', {}), 'Đã huỷ đơn'),
              ),
            ]);
            return c.maxWidth < 640
                ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [info, const SizedBox(height: 8), btns])
                : Row(children: [Expanded(child: info), const SizedBox(width: 8), btns]);
          }),
        ),
      const SizedBox(height: 10),
      Text.rich(
        const TextSpan(children: [
          TextSpan(text: 'Đối chiếu sao kê ngân hàng theo '),
          TextSpan(text: 'nội dung chuyển khoản', style: TextStyle(fontWeight: FontWeight.w700)),
          TextSpan(text: ' và số tiền trước khi bấm "Đã nhận tiền". Gói được kích hoạt ngay, hạn cộng dồn nếu đang còn hạn.'),
        ]),
        style: TextStyle(color: n.mut, fontSize: 13),
      ),
    ]);
  }

  // ---- cài đặt nền tảng
  String _backupText(Map? l) {
    if (l == null) return 'Chưa có bản sao lưu nào. Bản đầu tiên sẽ chạy trong vài phút sau khi máy chủ bật.';
    final t = hrWhen(l['at'] as int);
    return l['ok'] == true
        ? 'Lần gần nhất: $t · ${l['file']} (${((l['size'] as num) / 1048576).toStringAsFixed(1)} MB) · ${l['dir']}'
        : 'Lần gần nhất ($t) bị lỗi: ${l['error']}';
  }

  Future<void> _save() => _run(() async {
    int price(String k) => int.tryParse(_c('p_$k').text.replaceAll(RegExp(r'\D'), '')) ?? 0;
    await s.api.post('/api/platform/settings', {
      for (final e in _sw.entries) e.key: e.value,
      'backupDir': _c('backupDir').text.trim(),
      'siteUrl': _c('siteUrl').text.trim(),
      'windowsUrl': _c('windowsUrl').text.trim(),
      'bank': {'bin': _bin, 'account': _c('account').text.trim(), 'name': _c('bname').text.trim()},
      'prices': {for (final k in _planKeys) k: price(k)},
      'smtp': {'host': _c('host').text.trim(), 'port': int.tryParse(_c('port').text.trim()) ?? 587, 'user': _c('user').text.trim(), 'pass': _c('pass').text, 'from': _c('from').text.trim()},
      'turn': {'keyId': _c('turnKey').text.trim(), 'token': _c('turnToken').text},
    });
    if (s.company.isNotEmpty) await s.loadBootstrap(); // công tắc tính năng đổi thì các mục của app đổi theo
  }, 'Đã lưu cài đặt nền tảng');

  Future<void> _smtpTest() async {
    final to = TextEditingController(text: '${s.me['email'] ?? ''}');
    final ok = await showWebModal<bool>(
      context,
      builder: (c) => ModalBody(
        title: 'Gửi thư thử',
        icon: 'send',
        children: [
          const SizedBox(height: 14),
          Fl('Gửi tới email', TextField(controller: to, autofocus: true, keyboardType: TextInputType.emailAddress, style: flText, decoration: flInput(c))),
          formActions([Btn('Thôi', onTap: () => Navigator.pop(c, false)), Btn.primary('Gửi', onTap: () => Navigator.pop(c, true))]),
        ],
      ),
    );
    final addr = to.text.trim();
    to.dispose();
    if (ok == true && addr.isNotEmpty && mounted) await _run(() => s.api.post('/api/platform/smtp-test', {'to': addr}), 'Đã gửi thư thử. Kiểm tra hộp thư (cả Thư rác).', false);
  }

  // form.vstack trong section.panel: ô .fl, ô chọn .chk, tiêu đề nhóm .sub-h
  Widget _settings(Neo n) {
    final st = _bill!['settings'] as Map;
    final banks = (_bill!['banks'] ?? {}) as Map;
    final turn = (st['turn'] ?? {}) as Map, backup = (st['backup'] ?? {}) as Map, smtp = (st['smtp'] ?? {}) as Map;
    const gap = SizedBox(height: 12);
    Widget note(List<InlineSpan> t) => Text.rich(TextSpan(children: t), style: TextStyle(color: n.mut, fontSize: 13));
    Widget fl(String k, String label, {String? hint, bool secret = false, TextInputType? kb}) => Fl(
      label,
      TextField(controller: _c(k), obscureText: secret, keyboardType: kb, autocorrect: false, style: flText, decoration: flInput(context, hint: hint)),
    );
    // label.chk: ô chọn 18 + chữ 14 dòng 1.5
    Widget chk(String k, List<InlineSpan> t) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _sw[k] = !(_sw[k] == true)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: SizedBox.square(
            dimension: 20,
            child: Checkbox(
              value: _sw[k] == true,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
              side: BorderSide(color: n.mut, width: 1.5),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
              onChanged: (v) => setState(() => _sw[k] = v == true),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text.rich(TextSpan(children: t), style: const TextStyle(fontSize: 14, height: 1.5))),
      ]),
    );
    Widget row(List<(Widget, int)> xs) => LayoutBuilder(
      builder: (context, c) => c.maxWidth < xs.length * 210
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final (i, x) in xs.indexed) ...[if (i > 0) gap, x.$1]])
          : Row(crossAxisAlignment: CrossAxisAlignment.end, children: [for (final (i, x) in xs.indexed) ...[if (i > 0) const SizedBox(width: 10), x.$2 == 0 ? SizedBox(width: 100, child: x.$1) : Expanded(flex: x.$2, child: x.$1)]]),
    );
    final b = const TextStyle(fontWeight: FontWeight.w700);
    final items = <Widget>[
      fl('siteUrl', 'Địa chỉ trang web (dùng trong thư, mã QR)', hint: 'https://app.tencongty.vn', kb: TextInputType.url),
      subH(context, 'Trang giới thiệu và dùng thử', top: 0),
      chk('landing', [
        const TextSpan(text: 'Khách mở trang bằng trình duyệt thấy trang giới thiệu ('),
        TextSpan(text: 'xem', style: TextStyle(color: n.acct, decoration: TextDecoration.underline, decorationColor: n.acct)),
        const TextSpan(text: '); bỏ chọn để vào thẳng màn hình đăng nhập'),
      ]),
      chk('demoEnabled', const [TextSpan(text: 'Cho khách dùng thử: mỗi người nhận một công ty mẫu riêng, tự xoá sau 24 giờ')]),
      chk('signupBusiness', const [TextSpan(text: 'Cho người ngoài tự đăng ký công ty mới trên máy chủ này (tắt khi chỉ dùng nội bộ; nhân viên vẫn tạo tài khoản qua link mời)')]),
      subH(context, 'Tính năng đang tạm cất', top: 0),
      note(const [TextSpan(text: 'Bỏ chọn thì tính năng biến mất khỏi app của mọi công ty; dữ liệu cũ vẫn giữ, chọn lại là dùng tiếp.')]),
      chk('featAttendance', const [TextSpan(text: 'Chấm công, bảng công, ca làm (tắt thì mục này chỉ còn Đơn từ)')]),
      chk('featMoney', const [TextSpan(text: 'Phần tiền: sổ Thu chi, dòng tiền trên Dashboard, bảng lương')]),
      chk('featJobs', const [TextSpan(text: 'Tìm việc và Tuyển dụng (Beta)')]),
      chk('featPlans', const [TextSpan(text: 'Gói, thanh toán và xác minh doanh nghiệp')]),
      fl('windowsUrl', 'Đường dẫn tải app Windows', hint: 'https://…/BexBusiness-Setup.exe', kb: TextInputType.url),
      subH(context, 'Phòng thoại khi khác mạng (máy chủ TURN)', top: 0),
      note([
        const TextSpan(
          text: 'Âm thanh và màn hình đi thẳng giữa các máy. Khi hai máy ở hai mạng khác nhau (mạng công ty, 4G, NAT chặt) có thể không nối được và kẹt ở "Đang kết nối". Cài TURN của Cloudflare (miễn phí 1.000 GB mỗi tháng): Cloudflare → Realtime → TURN Server → Create, rồi dán ',
        ),
        TextSpan(text: 'Turn Token ID', style: b),
        const TextSpan(text: ' và '),
        TextSpan(text: 'API Token', style: b),
        const TextSpan(text: ' vào đây.'),
      ]),
      row([(fl('turnKey', 'Turn Token ID'), 1), (fl('turnToken', 'API Token${turn['hasToken'] == true ? ' (để trống = giữ nguyên)' : ''}', secret: true), 1)]),
      turn['ok'] == true
          ? Row(children: [NeoIcon('check', size: 14, color: n.good), const SizedBox(width: 4), Text('TURN đang chạy', style: TextStyle(fontSize: 13, color: n.good))])
          : Text(
              '${turn['err'] ?? ''}'.isNotEmpty ? 'Chưa xin được mật khẩu TURN: ${turn['err']}' : 'Chưa cài TURN: chỉ dùng STUN (đủ khi mọi người cùng mạng hoặc mạng nhà thông thường).',
              style: TextStyle(fontSize: 13, color: '${turn['err'] ?? ''}'.isNotEmpty ? n.bad : n.mut),
            ),
      subH(context, 'Sao lưu dữ liệu', top: 0),
      note([
        TextSpan(text: 'Máy chủ tự sao lưu mỗi ngày (giữ ${backup['keep']} bản gần nhất, kèm tệp tải lên). Nên chọn thư mục ở '),
        TextSpan(text: 'ổ khác', style: b),
        const TextSpan(text: ', ổ USB hoặc thư mục OneDrive / Google Drive để còn dữ liệu khi ổ chính hỏng.'),
      ]),
      fl('backupDir', 'Thư mục sao lưu', hint: '${backup['defaultDir'] ?? ''}'),
      Row(children: [
        Expanded(child: Text(_backupLine ?? _backupText(backup['last'] as Map?), style: TextStyle(color: n.mut, fontSize: 13))),
        const SizedBox(width: 10),
        Btn('Sao lưu ngay', onTap: () => _run(() async {
          final r = await s.api.post('/api/platform/backup', {}) as Map;
          setState(() => _backupLine = _backupText(r));
        }, 'Đã sao lưu', false)),
      ]),
      subH(context, 'Tài khoản nhận tiền (VietQR)', top: 0),
      row([
        (
          Fl(
            'Ngân hàng',
            DropdownButtonFormField<String>(
              initialValue: banks.containsKey(_bin) ? _bin : null,
              isExpanded: true,
              dropdownColor: n.card,
              icon: NeoIcon('chevD', size: 16, color: n.tx),
              style: flText.copyWith(color: n.tx, fontFamily: 'BeVietnamPro'),
              decoration: flInput(context),
              items: [for (final e in banks.entries) DropdownMenuItem(value: '${e.key}', child: Text('${e.value}', overflow: TextOverflow.ellipsis))],
              onChanged: (v) => setState(() => _bin = v!),
            ),
          ),
          1,
        ),
        (fl('account', 'Số tài khoản', kb: TextInputType.number), 1),
        (fl('bname', 'Tên chủ tài khoản'), 1),
      ]),
      subH(context, 'Giá gói mỗi tháng (₫)', top: 0),
      row([(fl('p_starter', 'Khởi nghiệp', kb: TextInputType.number), 1), (fl('p_business', 'Doanh nghiệp', kb: TextInputType.number), 1), (fl('p_premium', 'Cao cấp', kb: TextInputType.number), 1)]),
      Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        subH(context, 'Gửi email (SMTP)', top: 0),
        if (_bill!['smtpEnv'] == true) const WChip('đang dùng biến môi trường'),
      ]),
      note(const [TextSpan(text: 'Dùng cho quên mật khẩu và thư mời. Gmail: smtp.gmail.com, cổng 587, mật khẩu ứng dụng (App Password).')]),
      row([(fl('host', 'Máy chủ SMTP', hint: 'smtp.gmail.com'), 2), (fl('port', 'Cổng', kb: TextInputType.number), 0)]),
      row([(fl('user', 'Tài khoản'), 1), (fl('pass', 'Mật khẩu${smtp['hasPass'] == true ? ' (để trống = giữ nguyên)' : ''}', secret: true), 1)]),
      fl('from', 'Người gửi', hint: 'NeoBusiness <no-reply@tencongty.vn>'),
      Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: [Btn('Gửi thư thử', onTap: _smtpTest), Btn.primary('Lưu cài đặt', onTap: _save)]),
    ];
    return WPanel(title: 'Cài đặt nền tảng', icon: 'gear', titleGap: 4, children: [
      for (final (i, w) in items.indexed) ...[if (i > 0) gap, i == items.length - 1 ? Align(alignment: Alignment.centerRight, child: w) : w],
    ]);
  }
}

/// Tạo tài khoản quản trị nền tảng riêng (transferDialog của web).
class _TransferDialog extends StatefulWidget {
  const _TransferDialog(this.s, {required this.mixed});
  final Store s;
  final bool mixed;
  @override
  State<_TransferDialog> createState() => _TransferDialogState();
}

class _TransferDialogState extends State<_TransferDialog> {
  final _name = TextEditingController(text: 'Quản trị NeoBusiness'), _email = TextEditingController(), _pw = TextEditingController(), _pw2 = TextEditingController(), _cur = TextEditingController();
  late bool _keep = !widget.mixed;
  String? _err;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_name, _email, _pw, _pw2, _cur]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (_pw.text != _pw2.text) return setState(() => _err = 'Hai lần nhập mật khẩu chưa khớp');
    setState(() => _busy = true);
    try {
      final r = await widget.s.api.post('/api/platform/transfer', {'name': _name.text.trim(), 'email': _email.text.trim(), 'password': _pw.text, 'currentPassword': _cur.text, 'keepMine': _keep}) as Map;
      if (!mounted) return;
      final msg = r['kept'] == true ? 'Đã thêm tài khoản quản trị nền tảng' : 'Đã tạo tài khoản quản trị riêng. Đăng nhập bằng ${_email.text.trim()} để quản trị nền tảng.';
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.pop(context);
      messenger?.showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 7)));
      if (r['kept'] != true) await widget.s.loadBootstrap(); // mất quyền nền tảng: mục Quản lý nền tảng biến mất
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _err = e.message;
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    Widget tf(TextEditingController c, String label, {bool secret = false, TextInputType? kb}) => webField(context, label, webInput(c, pw: secret, type: kb));
    return ModalBody(
      title: 'Tài khoản quản trị nền tảng riêng',
      icon: 'shield',
      children: [
        const SizedBox(height: 12),
        Text(
          'Tạo một tài khoản chỉ dùng để quản trị NeoBusiness: duyệt xác minh, đổi gói, sao lưu, thống kê. Tài khoản này không thuộc công ty nào. Đăng nhập lần đầu sẽ phải bật xác thực 2 lớp.',
          style: TextStyle(color: n.mut),
        ),
        tf(_name, 'Tên hiển thị'),
        tf(_email, 'Email đăng nhập (email riêng, chưa dùng cho tài khoản nào)', kb: TextInputType.emailAddress),
        tf(_pw, 'Mật khẩu cho tài khoản mới (ít nhất 8 ký tự)', secret: true),
        tf(_pw2, 'Nhập lại mật khẩu', secret: true),
        tf(_cur, 'Mật khẩu hiện tại của bạn (để xác nhận)', secret: true),
        const SizedBox(height: 12),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _keep = !_keep),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox.square(
              dimension: 20,
              child: Checkbox(
                value: _keep,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
                side: BorderSide(color: n.mut, width: 1.5),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                onChanged: (v) => setState(() => _keep = v == true),
              ),
            ),
            const SizedBox(width: 10),
            const Expanded(child: Text('Giữ quyền quản trị nền tảng ở tài khoản đang dùng', style: TextStyle(fontSize: 14, height: 1.5))),
          ]),
        ),
        const SizedBox(height: 12),
        Text(
          widget.mixed
              ? 'Bỏ chọn ô trên (khuyên dùng): tài khoản đang dùng chỉ còn là tài khoản công ty, mục Quản lý nền tảng biến mất. Đăng nhập tài khoản mới để quản trị nền tảng.'
              : 'Bỏ chọn nếu muốn chuyển hẳn quyền sang tài khoản mới.',
          style: TextStyle(color: n.mut, fontSize: 13),
        ),
        if (_err != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_err!, style: TextStyle(color: n.bad, fontSize: 14, fontWeight: FontWeight.w600))),
        const SizedBox(height: 12),
        Btn.primary('Tạo tài khoản quản trị', block: true, onTap: _busy ? null : _submit),
      ],
    );
  }
}
