import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'company_settings.dart';
import 'jobs.dart';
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
    return LayoutBuilder(
      builder: (context, c) {
        final pad = c.maxWidth >= 760 ? 24.0 : 14.0;
        final wide = c.maxWidth >= 760;
        final gap = [const SizedBox(height: 16)];
        return AbsorbPointer(
          absorbing: _busy,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              HrHeader(Icons.public, 'Quản lý nền tảng', 'Các công ty trên NeoBusiness: gói, yêu cầu xác minh và tích', pad: pad),
              if (_busy) const LinearProgressIndicator(minHeight: 2) else const SizedBox(height: 2),
              Padding(
                padding: EdgeInsets.fromLTRB(pad, 14, pad, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_admins != null) ...[_adminPanel(n), ...gap],
                    if (_need2fa)
                      AdminPanel(
                        'Bật xác thực 2 lớp trước',
                        icon: Icons.shield_outlined,
                        note: 'Quản lý nền tảng điều khiển mọi công ty trên NeoBusiness, nên tài khoản dùng nó phải có xác thực 2 lớp (mã 6 số trên điện thoại khi đăng nhập).',
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: FilledButton.icon(onPressed: _open2fa, icon: const Icon(Icons.shield_outlined, size: 18), label: const Text('Bật ở Cài đặt → Bảo mật')),
                          ),
                        ],
                      )
                    else if (_err != null)
                      Text(_err!, style: TextStyle(color: n.bad))
                    else if (_co == null)
                      const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
                    else ...[
                      if (_stats != null) ...[_statsPanel(n, _stats!), ...gap],
                      ..._requests(n),
                      _companies(n, wide),
                      ...gap,
                      _updatesPanel(n, wide),
                      ...gap,
                      _orders(n),
                      ...gap,
                      _settings(n, wide),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ---- tài khoản quản trị nền tảng (platformAdminPanel)
  Widget _adminPanel(Neo n) {
    final mixed = s.companies.isNotEmpty;
    return AdminPanel(
      'Tài khoản quản trị nền tảng',
      icon: Icons.shield_outlined,
      children: [
        if (mixed)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              'Tài khoản bạn đang dùng vừa quản trị cả nền tảng, vừa là thành viên công ty ${s.companies.map((c) => c['name']).join(', ')}. Nên tạo một tài khoản riêng chỉ để quản trị nền tảng (không thuộc công ty nào, có xác thực 2 lớp), rồi bỏ quyền nền tảng ở tài khoản này.',
              style: TextStyle(color: hrWarn(context)),
            ),
          ),
        for (final (i, u) in _admins!.indexed)
          HrRow(
            divider: i > 0,
            leading: Icon(Icons.person_outline, color: n.mut),
            title: '${u['name']}',
            sub: '${u['email']}',
            actions: [
              (u['companies'] ?? 0) as int > 0 ? HrChip('Thuộc ${u['companies']} công ty', tone: 'warn') : const HrChip('Chỉ quản trị'),
              u['twoFactor'] == true ? const HrChip('Xác thực 2 lớp', tone: 'good') : const HrChip('Chưa có xác thực 2 lớp', tone: 'bad'),
            ],
          ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: (mixed ? FilledButton.icon : OutlinedButton.icon)(
            onPressed: () => showDialog(context: context, builder: (_) => _TransferDialog(s, mixed: mixed)).then((_) => _load()),
            icon: const Icon(Icons.add, size: 18),
            label: Text(mixed ? 'Tách tài khoản quản trị riêng' : 'Thêm người quản trị'),
          ),
        ),
      ],
    );
  }

  // ---- tổng quan (platformStats)
  Widget _statsPanel(Neo n, Map st) {
    final days = (st['days'] as List).cast<Map>();
    final max = days.fold<int>(1, (a, x) => (x['users'] as int) > a ? x['users'] as int : a);
    final up = (st['uptime'] as int) > 86400 ? '${(st['uptime'] as int) ~/ 86400} ngày' : '${(st['uptime'] as int) ~/ 3600} giờ';
    final plans = (st['plans'] as Map).entries.map((e) => '${(st['planNames'] as Map)[e.key] ?? e.key} ${e.value}').join(', ');
    Widget tile(Object v, String l, String sub) => Container(
      width: 220,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$v', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
          Text(l, style: const TextStyle(fontWeight: FontWeight.w600)),
          Text(sub, style: TextStyle(color: n.mut, fontSize: 12)),
        ],
      ),
    );
    String dm(String d) => '${d.substring(8)}/${d.substring(5, 7)}';
    return AdminPanel(
      'Tổng quan nền tảng',
      icon: Icons.insights_outlined,
      note: 'Máy chủ ${st['version']} · chạy liên tục $up',
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            tile(st['users'], 'Người dùng', '+${st['new7']} tuần này · +${st['new30']} 30 ngày'),
            tile(st['online'], 'Đang trực tuyến', '${st['active7']} người đăng nhập trong 7 ngày'),
            tile(st['companies'], 'Công ty', '${st['verified']} đã xác minh · $plans'),
            tile(st['noCompany'], 'Chưa vào công ty nào', '${st['personal']} tài khoản cá nhân · ${st['business']} doanh nghiệp'),
            tile(st['msgs1'], 'Tin nhắn 24 giờ', '${st['msgs7']} trong 7 ngày'),
            tile(st['jobsOpen'], 'Tin tuyển đang mở', '${st['applications7']} hồ sơ tuần này · ${st['joinsPending']} người chờ duyệt vào công ty'),
          ],
        ),
        const SizedBox(height: 16),
        Text('NGƯỜI ĐĂNG KÝ MỚI, 30 NGÀY', style: TextStyle(color: n.mut, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: .5)),
        const SizedBox(height: 8),
        Semantics(
          label: 'Người đăng ký mới theo ngày trong 30 ngày qua',
          child: SizedBox(
            height: 80,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final x in days)
                  Expanded(
                    child: Tooltip(
                      message: '${dm('${x['day']}')}: ${x['users']} người, ${x['companies']} công ty',
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 1),
                        height: 2 + 78 * (x['users'] as int) / max,
                        decoration: BoxDecoration(color: n.acc, borderRadius: BorderRadius.circular(2)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Row(
          children: [
            Text(days.isEmpty ? '' : dm('${days.first['day']}'), style: TextStyle(color: n.faint, fontSize: 12)),
            const Spacer(),
            Text('Hôm nay', style: TextStyle(color: n.faint, fontSize: 12)),
          ],
        ),
        const SizedBox(height: 8),
        Text('Theo dõi máy chủ còn sống: thêm địa chỉ /api/health vào UptimeRobot (miễn phí), kiểu HTTP(s), 5 phút một lần.', style: TextStyle(color: n.mut, fontSize: 13)),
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
        AdminPanel('Yêu cầu xác minh', children: [Text('Không có yêu cầu nào đang chờ.', style: TextStyle(color: n.mut))]),
        const SizedBox(height: 16),
      ];
    }
    return [
      for (final c in pending) ...[
        Builder(
          builder: (context) {
            final id = c['id'] as int;
            final r = (c['request'] ?? {}) as Map;
            final allowed = ((plans[c['plan']] as Map)['badges'] as List).cast<String>();
            final badge = _vBadge[id] ?? (allowed.contains(r['badge']) ? r['badge'] as String : allowed.firstOrNull);
            final note = _vNote[id] ??= TextEditingController();
            Widget row(String k, String v) => Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 140, child: Text(k, style: TextStyle(color: n.mut))),
                  Expanded(child: SelectableText(v)),
                ],
              ),
            );
            Future<void> decide(String verify) => _run(() => s.api.post('/api/platform/companies/$id', {'verify': verify, 'badge': badge, 'note': note.text.trim()}), 'Đã cập nhật');
            return AdminPanel(
              '${c['name']}',
              children: [
                const Align(alignment: Alignment.centerLeft, child: HrChip('Chờ duyệt', tone: 'warn')),
                const SizedBox(height: 10),
                row('Tên đăng ký', '${r['legalName'] ?? ''}'),
                row('Mã số thuế', '${r['taxCode'] ?? ''} · tra cứu tại dangkykinhdoanh.gov.vn và tracuunnt.gdt.gov.vn'),
                row('Đại diện pháp luật', '${r['legalRep'] ?? ''}'),
                row('Liên hệ', '${r['contactEmail'] ?? ''} · ${r['phone'] ?? ''} · ${r['website'] ?? ''}'),
                row('Gói hiện tại', '${c['planName'] ?? ''}'),
                row('Xin loại tích', '${badges[r['badge']] ?? ''}'),
                row('Ghi chú', '${r['note'] ?? ''}'),
                row('Người gửi', '${r['by'] ?? ''} · ${r['at'] is int ? hrWhen(r['at'] as int) : ''}'),
                const SizedBox(height: 8),
                Text(
                  'Chỉ duyệt khi: mã số thuế đang hoạt động, tên khớp đăng ký kinh doanh, người gửi là người đại diện hoặc có giấy uỷ quyền. Tích Đỏ chỉ cấp cho cơ quan nhà nước có văn bản xác nhận.',
                  style: TextStyle(color: n.mut, fontSize: 13),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 220,
                      child: DropdownButtonFormField<String>(
                        initialValue: badge,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Cấp tích'),
                        items: [for (final k in allowed) DropdownMenuItem(value: k, child: Text('${badges[k]}'))],
                        onChanged: (v) => setState(() => _vBadge[id] = v!),
                      ),
                    ),
                    SizedBox(
                      width: 280,
                      child: TextField(
                        controller: note,
                        decoration: const InputDecoration(labelText: 'Ghi chú (bắt buộc khi từ chối)'),
                      ),
                    ),
                    FilledButton(onPressed: () => decide('approve'), child: const Text('Duyệt')),
                    FilledButton(style: FilledButton.styleFrom(backgroundColor: n.bad), onPressed: () => decide('reject'), child: const Text('Từ chối')),
                  ],
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
      ],
    ];
  }

  // ---- tất cả công ty: đổi gói, thu hồi tích
  Widget _companies(Neo n, bool wide) {
    final cos = (_co!['companies'] as List).cast<Map>();
    final plans = _co!['plans'] as Map;
    const vs = {'none': 'Chưa xác minh', 'pending': 'Đang chờ duyệt', 'verified': 'Đã xác minh', 'rejected': 'Bị từ chối'};
    return AdminPanel(
      'Tất cả công ty (${cos.length})',
      children: [
        for (final (i, c) in cos.indexed)
          Builder(
            builder: (context) {
              final id = c['id'] as int;
              final plan = _plan[id] ?? c['plan'] as String;
              final name = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text('${c['name']}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                      ),
                      const SizedBox(width: 4),
                      companyBadge(c, 16),
                    ],
                  ),
                  Text(
                    'Tạo ${hrDate(c['createdAt'] as int)} · ${c['members']} người · ${vs[c['verifyStatus']] ?? c['verifyStatus']}${c['badgeName'] != null ? ' · ${c['badgeName']}' : ''}',
                    style: TextStyle(color: n.faint, fontSize: 12),
                  ),
                ],
              );
              final acts = Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 170,
                    child: DropdownButtonFormField<String>(
                      initialValue: plan,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Gói', isDense: true),
                      items: [for (final e in plans.entries) DropdownMenuItem(value: '${e.key}', child: Text('${(e.value as Map)['name']}'))],
                      onChanged: (v) => setState(() => _plan[id] = v!),
                    ),
                  ),
                  OutlinedButton(onPressed: () => _run(() => s.api.post('/api/platform/companies/$id', {'plan': plan}), 'Đã cập nhật'), child: const Text('Lưu gói')),
                  if (c['verifyStatus'] == 'verified')
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(foregroundColor: n.bad),
                      onPressed: () => _twice('revoke$id', () => s.api.post('/api/platform/companies/$id', {'verify': 'revoke', 'note': 'Thu hồi bởi chủ nền tảng'}), 'Đã cập nhật'),
                      child: Text(_sure.contains('revoke$id') ? 'Bấm lần nữa để thu hồi' : 'Thu hồi tích'),
                    ),
                ],
              );
              return Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: i == 0 ? Colors.transparent : n.line)),
                ),
                child: wide
                    ? Row(
                        children: [
                          Expanded(child: name),
                          const SizedBox(width: 12),
                          acts,
                        ],
                      )
                    : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [name, const SizedBox(height: 8), acts]),
              );
            },
          ),
      ],
    );
  }

  // ---- "Có gì mới?"
  Widget _updatesPanel(Neo n, bool wide) => AdminPanel(
    'Đăng mục "Có gì mới?"',
    icon: Icons.auto_awesome_outlined,
    note: 'Hiện trên Trang chủ của mọi công ty. Dùng để báo tính năng mới, cải tiến, sửa lỗi.',
    children: [
      panelPair(
        wide,
        TextField(
          controller: _uv,
          maxLength: 20,
          decoration: const InputDecoration(labelText: 'Phiên bản', hintText: 'v0.6', counterText: ''),
        ),
        DropdownButtonFormField<String>(
          initialValue: _utagSel,
          decoration: const InputDecoration(labelText: 'Loại'),
          items: [for (final e in _utag.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) => setState(() => _utagSel = v!),
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _ut,
        maxLength: 120,
        decoration: const InputDecoration(labelText: 'Tiêu đề', counterText: ''),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _ub,
        maxLength: 3000,
        minLines: 3,
        maxLines: 6,
        decoration: const InputDecoration(labelText: 'Nội dung', counterText: ''),
      ),
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton(
          onPressed: () async {
            if (_ut.text.trim().isEmpty || _ub.text.trim().isEmpty) return adminToast(context, 'Nhập tiêu đề và nội dung');
            if (await _run(() => s.api.post('/api/platform/updates', {'version': _uv.text.trim(), 'tag': _utagSel, 'title': _ut.text.trim(), 'body': _ub.text.trim()}), 'Đã đăng cập nhật')) {
              _uv.clear();
              _ut.clear();
              _ub.clear();
            }
          },
          child: const Text('Đăng cập nhật'),
        ),
      ),
      const SizedBox(height: 12),
      for (final (i, u) in _updates.indexed)
        HrRow(
          divider: i > 0,
          leading: HrChip(_utag[u['tag']] ?? '${u['tag']}', tone: u['tag'] == 'fix' ? 'warn' : u['tag'] == 'new' ? 'good' : ''),
          title: '${'${u['version'] ?? ''}'.isNotEmpty ? '${u['version']} · ' : ''}${u['title']}',
          sub: u['at'] is int ? hrDate(u['at'] as int) : null,
          note: '${u['body'] ?? ''}',
          actions: [
            IconButton(
              tooltip: 'Xoá',
              color: n.bad,
              onPressed: () => _run(() => s.api.post('/api/platform/updates/${u['id']}/delete')),
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
    ],
  );

  // ---- đơn thanh toán chờ xác nhận
  Widget _orders(Neo n) {
    final pend = ((_bill!['orders'] ?? []) as List).cast<Map>().where((o) => o['status'] == 'pending').toList();
    return AdminPanel(
      'Đơn thanh toán chờ xác nhận · ${pend.length}',
      icon: Icons.workspace_premium_outlined,
      children: [
        if (pend.isEmpty) Text('Không có đơn nào chờ.', style: TextStyle(color: n.mut)),
        for (final (i, o) in pend.indexed)
          HrRow(
            divider: i > 0,
            leading: HrChip('Chờ', tone: 'warn'),
            title: '${o['company']} · ${o['planName']} ${o['months']} tháng · ${vnd(o['amount'] as num)}',
            sub: 'Nội dung ${o['code']} · ${hrWhen(o['at'] as int)}',
            actions: [
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: n.good),
                onPressed: () => _twice('ok${o['id']}', () => s.api.post('/api/platform/billing/orders/${o['id']}/confirm', {}), 'Đã kích hoạt gói'),
                icon: const Icon(Icons.check, size: 16),
                label: Text(_sure.contains('ok${o['id']}') ? 'Bấm lần nữa để xác nhận' : 'Đã nhận tiền'),
              ),
              OutlinedButton(
                onPressed: () => _twice('no${o['id']}', () => s.api.post('/api/platform/billing/orders/${o['id']}/reject', {}), 'Đã huỷ đơn'),
                child: Text(_sure.contains('no${o['id']}') ? 'Bấm lần nữa để xác nhận' : 'Chưa nhận'),
              ),
            ],
          ),
        const SizedBox(height: 10),
        Text(
          'Đối chiếu sao kê ngân hàng theo nội dung chuyển khoản và số tiền trước khi bấm "Đã nhận tiền". Gói được kích hoạt ngay, hạn cộng dồn nếu đang còn hạn.',
          style: TextStyle(color: n.mut, fontSize: 13),
        ),
      ],
    );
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
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Gửi thư thử'),
        content: SizedBox(
          width: 360,
          child: TextField(
            controller: to,
            autofocus: true,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Gửi tới email'),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Thôi')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Gửi')),
        ],
      ),
    );
    final addr = to.text.trim();
    to.dispose();
    if (ok == true && addr.isNotEmpty && mounted) await _run(() => s.api.post('/api/platform/smtp-test', {'to': addr}), 'Đã gửi thư thử. Kiểm tra hộp thư (cả Thư rác).', false);
  }

  Widget _settings(Neo n, bool wide) {
    final st = _bill!['settings'] as Map;
    final banks = (_bill!['banks'] ?? {}) as Map;
    final turn = (st['turn'] ?? {}) as Map, backup = (st['backup'] ?? {}) as Map, smtp = (st['smtp'] ?? {}) as Map;
    Widget sub(String t, [Widget? extra]) => Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 6),
      child: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(t.toUpperCase(), style: TextStyle(color: n.mut, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: .5)),
          ?extra,
        ],
      ),
    );
    Widget note(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(t, style: TextStyle(color: n.mut, fontSize: 13)),
    );
    Widget tf(String k, String label, {String? hint, bool secret = false, TextInputType? kb}) => TextField(
      controller: _c(k),
      obscureText: secret,
      keyboardType: kb,
      autocorrect: false,
      decoration: InputDecoration(labelText: label, hintText: hint),
    );
    Widget sw(String k, String t) => swRow(context, t, null, _sw[k] == true, (v) => setState(() => _sw[k] = v));
    Widget grid(List<Widget> xs) => wide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, x) in xs.indexed) ...[if (i > 0) const SizedBox(width: 10), Expanded(child: x)],
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, x) in xs.indexed) ...[if (i > 0) const SizedBox(height: 10), x],
            ],
          );
    return AdminPanel(
      'Cài đặt nền tảng',
      icon: Icons.settings_outlined,
      children: [
        tf('siteUrl', 'Địa chỉ trang web (dùng trong thư, mã QR)', hint: 'https://app.tencongty.vn', kb: TextInputType.url),
        sub('Trang giới thiệu và dùng thử'),
        sw('landing', 'Khách mở trang bằng trình duyệt thấy trang giới thiệu (/gioi-thieu); bỏ chọn để vào thẳng màn hình đăng nhập'),
        sw('demoEnabled', 'Cho khách dùng thử: mỗi người nhận một công ty mẫu riêng, tự xoá sau 24 giờ'),
        sw('signupBusiness', 'Cho người ngoài tự đăng ký công ty mới trên máy chủ này (tắt khi chỉ dùng nội bộ; nhân viên vẫn tạo tài khoản qua link mời)'),
        sub('Tính năng đang tạm cất'),
        note('Bỏ chọn thì tính năng biến mất khỏi app của mọi công ty; dữ liệu cũ vẫn giữ, chọn lại là dùng tiếp.'),
        sw('featAttendance', 'Chấm công, bảng công, ca làm (tắt thì mục này chỉ còn Đơn từ)'),
        sw('featMoney', 'Phần tiền: sổ Thu chi, dòng tiền trên Dashboard, bảng lương'),
        sw('featJobs', 'Tìm việc và Tuyển dụng (Beta)'),
        sw('featPlans', 'Gói, thanh toán và xác minh doanh nghiệp'),
        const SizedBox(height: 8),
        tf('windowsUrl', 'Đường dẫn tải app Windows', hint: 'https://…/BexBusiness-Setup.exe', kb: TextInputType.url),
        sub('Phòng thoại khi khác mạng (máy chủ TURN)'),
        note(
          'Âm thanh và màn hình đi thẳng giữa các máy. Khi hai máy ở hai mạng khác nhau (mạng công ty, 4G, NAT chặt) có thể không nối được và kẹt ở "Đang kết nối". Cài TURN của Cloudflare (miễn phí 1.000 GB mỗi tháng): Cloudflare → Realtime → TURN Server → Create, rồi dán Turn Token ID và API Token vào đây.',
        ),
        grid([tf('turnKey', 'Turn Token ID'), tf('turnToken', 'API Token${turn['hasToken'] == true ? ' (để trống = giữ nguyên)' : ''}', secret: true)]),
        const SizedBox(height: 6),
        Text(
          turn['ok'] == true
              ? 'TURN đang chạy'
              : '${turn['err'] ?? ''}'.isNotEmpty
              ? 'Chưa xin được mật khẩu TURN: ${turn['err']}'
              : 'Chưa cài TURN: chỉ dùng STUN (đủ khi mọi người cùng mạng hoặc mạng nhà thông thường).',
          style: TextStyle(fontSize: 13, color: turn['ok'] == true ? n.good : '${turn['err'] ?? ''}'.isNotEmpty ? n.bad : n.mut),
        ),
        sub('Sao lưu dữ liệu'),
        note('Máy chủ tự sao lưu mỗi ngày (giữ ${backup['keep']} bản gần nhất, kèm tệp tải lên). Nên chọn thư mục ở ổ khác, ổ USB hoặc thư mục OneDrive / Google Drive để còn dữ liệu khi ổ chính hỏng.'),
        tf('backupDir', 'Thư mục sao lưu', hint: '${backup['defaultDir'] ?? ''}'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(_backupLine ?? _backupText(backup['last'] as Map?), style: TextStyle(color: n.mut, fontSize: 13)),
            OutlinedButton(
              onPressed: () => _run(() async {
                final r = await s.api.post('/api/platform/backup', {}) as Map;
                setState(() => _backupLine = _backupText(r));
              }, 'Đã sao lưu', false),
              child: const Text('Sao lưu ngay'),
            ),
          ],
        ),
        sub('Tài khoản nhận tiền (VietQR)'),
        grid([
          DropdownButtonFormField<String>(
            initialValue: banks.containsKey(_bin) ? _bin : null,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Ngân hàng'),
            items: [for (final e in banks.entries) DropdownMenuItem(value: '${e.key}', child: Text('${e.value}', overflow: TextOverflow.ellipsis))],
            onChanged: (v) => setState(() => _bin = v!),
          ),
          tf('account', 'Số tài khoản', kb: TextInputType.number),
          tf('bname', 'Tên chủ tài khoản'),
        ]),
        sub('Giá gói mỗi tháng (₫)'),
        grid([tf('p_starter', 'Khởi nghiệp', kb: TextInputType.number), tf('p_business', 'Doanh nghiệp', kb: TextInputType.number), tf('p_premium', 'Cao cấp', kb: TextInputType.number)]),
        sub('Gửi email (SMTP)', _bill!['smtpEnv'] == true ? const HrChip('đang dùng biến môi trường') : null),
        note('Dùng cho quên mật khẩu và thư mời. Gmail: smtp.gmail.com, cổng 587, mật khẩu ứng dụng (App Password).'),
        grid([tf('host', 'Máy chủ SMTP', hint: 'smtp.gmail.com'), tf('port', 'Cổng', kb: TextInputType.number)]),
        const SizedBox(height: 10),
        grid([tf('user', 'Tài khoản'), tf('pass', 'Mật khẩu${smtp['hasPass'] == true ? ' (để trống = giữ nguyên)' : ''}', secret: true)]),
        const SizedBox(height: 10),
        tf('from', 'Người gửi', hint: 'NeoBusiness <no-reply@tencongty.vn>'),
        const SizedBox(height: 14),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton(onPressed: _smtpTest, child: const Text('Gửi thư thử')),
            FilledButton(onPressed: _save, child: const Text('Lưu cài đặt')),
          ],
        ),
      ],
    );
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
    Widget tf(TextEditingController c, String label, {bool secret = false, TextInputType? kb}) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: c,
        obscureText: secret,
        keyboardType: kb,
        decoration: InputDecoration(labelText: label),
      ),
    );
    return AlertDialog(
      title: const Text('Tài khoản quản trị nền tảng riêng'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Tạo một tài khoản chỉ dùng để quản trị NeoBusiness: duyệt xác minh, đổi gói, sao lưu, thống kê. Tài khoản này không thuộc công ty nào. Đăng nhập lần đầu sẽ phải bật xác thực 2 lớp.',
                style: TextStyle(color: n.mut),
              ),
              const SizedBox(height: 12),
              tf(_name, 'Tên hiển thị'),
              tf(_email, 'Email đăng nhập (email riêng, chưa dùng cho tài khoản nào)', kb: TextInputType.emailAddress),
              tf(_pw, 'Mật khẩu cho tài khoản mới (ít nhất 8 ký tự)', secret: true),
              tf(_pw2, 'Nhập lại mật khẩu', secret: true),
              tf(_cur, 'Mật khẩu hiện tại của bạn (để xác nhận)', secret: true),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _keep,
                onChanged: (v) => setState(() => _keep = v!),
                title: const Text('Giữ quyền quản trị nền tảng ở tài khoản đang dùng'),
              ),
              Text(
                widget.mixed
                    ? 'Bỏ chọn ô trên (khuyên dùng): tài khoản đang dùng chỉ còn là tài khoản công ty, mục Quản lý nền tảng biến mất. Đăng nhập tài khoản mới để quản trị nền tảng.'
                    : 'Bỏ chọn nếu muốn chuyển hẳn quyền sang tài khoản mới.',
                style: TextStyle(color: n.mut, fontSize: 13),
              ),
              if (_err != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_err!, style: TextStyle(color: n.bad))),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Thôi')),
        FilledButton(onPressed: _busy ? null : _submit, child: const Text('Tạo tài khoản quản trị')),
      ],
    );
  }
}
