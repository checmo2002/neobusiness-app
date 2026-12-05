import 'dart:math' show pi;

import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart' show VerifiedBadge, Ib;
import 'company_settings.dart' show adminToast;
import 'daily_kit.dart' show TopBar, Btn, WPanel, WChip, pagePad, warnOf;
import 'icon_paths.dart';
import 'icons.dart';
import 'jobs.dart' show hrWhen, hrDate;
import 'login.dart' show webField;
import 'requests.dart' show vnd;
import 'settings.dart';

// Giao diện từng gói (PLAN_LOOK của web): biểu tượng, hai màu dải, nhãn; premium là thẻ vàng.
const planLook = {
  'free': ('heart', Color(0xFF64748B), Color(0xFF94A3B8), 'Bắt đầu'),
  'starter': ('rocket', Color(0xFF0E9F8F), Color(0xFF34D399), 'Công ty nhỏ'),
  'business': ('building', Color(0xFF2F6BFF), Color(0xFF7C5CFF), 'Phổ biến'),
  'premium': ('crown', Color(0xFF2A1D00), Color(0xFF7A5300), 'Cao cấp nhất'),
};
const badgeInfo = {'gold': 'Tập đoàn, tổng công ty lớn', 'blue': 'Doanh nghiệp vừa và lớn', 'red': 'Cơ quan, đơn vị nhà nước', 'grey': 'Công ty nhỏ, hộ kinh doanh, startup'};
const paidPlans = ['starter', 'business', 'premium'];

/// .pcard của web: đầu thẻ dải màu (biểu tượng, nhãn, tên, giới hạn), thân thẻ giá, tích, quyền lợi, nút.
class PlanCard extends StatelessWidget {
  const PlanCard({super.key, required this.name, required this.icon, required this.tag, required this.limit, required this.colors, required this.price, required this.features, required this.footer, this.badges, this.cur = false, this.gold = false});
  final String name, icon, tag, limit;
  final (Color, Color) colors;
  final num price;
  final List<String> features;
  final Widget footer;
  final Widget? badges; // .pc-badges (gói công ty)
  final bool cur, gold;

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    const white = Colors.white;
    final head = Stack(clipBehavior: Clip.hardEdge, children: [
      Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: gold
                ? const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF1C1404), Color(0xFF4A3300)])
                : LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [colors.$1, colors.$2]),
          ),
        ),
      ),
      if (gold)
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(gradient: RadialGradient(center: Alignment.topRight, radius: 1.2, colors: [Color(0x73F5C400), Color(0x00F5C400)], stops: [0, .55])),
          ),
        ),
      // ::after: vòng tròn trắng mờ góc phải trên
      Positioned(right: -30, top: -30, child: Container(width: 120, height: 120, decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0x1FFFFFFF)))),
      Positioned(
        right: 14,
        top: 16,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          decoration: BoxDecoration(color: white.withValues(alpha: .22), borderRadius: BorderRadius.circular(9)),
          child: Text(tag, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: white)),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: gold ? null : white.withValues(alpha: .2),
              gradient: gold ? const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFE58A), Color(0xFFC99200)]) : null,
            ),
            child: NeoIcon(icon, size: 26, stroke: 2.2, color: gold ? const Color(0xFF3A2800) : white),
          ),
          const SizedBox(height: 12),
          gold
              ? ShaderMask(
                  shaderCallback: (r) => const LinearGradient(colors: [Color(0xFFFFF1A8), Color(0xFFF5C400), Color(0xFFFFE58A)]).createShader(r),
                  child: Text(name, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: white, height: 1.2)),
                )
              : Text(name, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: white, height: 1.2)),
          const SizedBox(height: 2),
          Text(limit, style: TextStyle(fontSize: 13, color: white.withValues(alpha: .85))),
        ]),
      ),
    ]);
    final body = Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text.rich(
          TextSpan(children: [
            TextSpan(text: price > 0 ? vnd(price) : '0 đ'),
            if (price > 0) TextSpan(text: ' /tháng', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: n.faint, letterSpacing: 0)),
          ]),
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -.44, fontFeatures: [FontFeature.tabularFigures()]),
        ),
        if (badges != null) ...[const SizedBox(height: 12), ConstrainedBox(constraints: const BoxConstraints(minHeight: 24), child: Align(alignment: Alignment.centerLeft, child: badges))],
        const SizedBox(height: 12),
        for (final (i, f) in features.indexed)
          Padding(
            padding: EdgeInsets.only(top: i > 0 ? 8 : 0),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.only(top: 1), child: NeoIcon('check', size: 16, stroke: 2.6, color: n.good)),
              const SizedBox(width: 8),
              Expanded(child: Text(f, style: const TextStyle(fontSize: 14, height: 1.4))),
            ]),
          ),
        const Spacer(),
        const SizedBox(height: 12),
        footer,
      ]),
    );
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: n.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: cur ? colors.$2 : n.line),
        boxShadow: cur ? [BoxShadow(color: colors.$2, spreadRadius: 2)] : null,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [head, Expanded(child: body)]),
    );
  }
}

/// .btn.cur-btn: "Gói hiện tại" chữ xanh, viền xanh nhạt; [soon]: "Sắp mở bán" chữ --mut.
class CurBtn extends StatelessWidget {
  const CurBtn(this.label, {super.key, this.soon = false});
  final String label;
  final bool soon;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final fg = soon ? n.mut : n.good;
    return Container(
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(10), border: Border.all(color: Neo.mix(n.good, .4, n.line))),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (!soon) ...[NeoIcon('check', size: 16, color: fg), const SizedBox(width: 8)],
        Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: fg)),
      ]),
    );
  }
}

/// Lưới .plans2: 4 cột (≤1250px: 2, ≤640px: 1), cách 16, các thẻ một hàng cao bằng nhau.
Widget plansGrid(BuildContext context, List<Widget> cards) {
  final vw = MediaQuery.sizeOf(context).width;
  final cols = vw <= 640 ? 1 : vw <= 1250 ? 2 : 4;
  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    for (var i = 0; i < cards.length; i += cols) ...[
      if (i > 0) const SizedBox(height: 16),
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var j = i; j < i + cols; j++) ...[if (j > i) const SizedBox(width: 16), Expanded(child: j < cards.length ? cards[j] : const SizedBox())],
        ]),
      ),
    ],
  ]);
}

/// Mục "Gói và xác minh" (view plan của web): gói hiện tại, bảng giá, tích xác minh, thanh toán VietQR.
/// Máy chủ chỉ cho quản trị viên công ty xem (/api/company), app hiện mục khi nền tảng bật tính năng "plans".
class PlanPage extends StatefulWidget {
  const PlanPage(this.store, {super.key});
  final Store store;
  @override
  State<PlanPage> createState() => _PlanPageState();
}

class _PlanPageState extends State<PlanPage> {
  Store get s => widget.store;
  Map? _d, _bill;
  String? _err;
  bool _busy = false;
  String _bplan = 'business';
  int _bmonths = 12;
  final _billKey = GlobalKey();
  final _v = {for (final k in ['legalName', 'taxCode', 'legalRep', 'contactEmail', 'phone', 'website', 'note']) k: TextEditingController()};
  String? _badge;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _v.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final d = await s.api.get('/api/company') as Map;
      Map? b;
      if (s.me['isAdmin'] == true) b = await s.api.get('/api/billing').catchError((_) => null) as Map?;
      if (!mounted) return;
      final req = (d['request'] ?? {}) as Map;
      for (final e in _v.entries) {
        e.value.text = '${req[e.key] ?? (e.key == 'contactEmail' ? s.me['email'] ?? '' : '')}';
      }
      _badge = req['badge'] as String?;
      if (b != null && _bill == null) _bplan = paidPlans.contains(b['plan']) ? b['plan'] as String : 'business';
      setState(() {
        _d = d;
        _bill = b;
        _err = null;
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _err = e.message);
    }
  }

  Future<void> _run(Future<void> Function() f, [String? ok]) async {
    setState(() => _busy = true);
    if (await tryApi(context, f, ok)) await _load();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final d = _d;
    final vw = MediaQuery.sizeOf(context).width;
    return Column(children: [
      TopBar(s, 'Gói và xác minh', sub: 'Gói đang dùng, giới hạn và tích xác minh doanh nghiệp'),
      Expanded(
        child: AbsorbPointer(
          absorbing: _busy,
          child: SingleChildScrollView(
            padding: pagePad(context),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1760),
                child: _err != null
                    ? Text(_err!, style: TextStyle(color: n.bad))
                    : d == null
                    ? Align(alignment: Alignment.centerLeft, child: Text('Đang tải…', style: TextStyle(color: n.mut)))
                    : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        _hero(n, d, vw > 900),
                        const SizedBox(height: 18),
                        _plans(n, d),
                        const SizedBox(height: 18),
                        _badges(n, d, vw),
                        const SizedBox(height: 18),
                        _verify(n, d),
                        if (_bill != null) ...[const SizedBox(height: 18), KeyedSubtree(key: _billKey, child: _billing(n, _bill!, vw > 760))],
                      ]),
              ),
            ),
          ),
        ),
      ),
    ]);
  }

  Map get _plansMap => (_d!['plans'] as Map);
  Map get _badgeNames => (_d!['badges'] as Map);
  Widget _badgeIcon(String k, double size) => VerifiedBadge({'badge': k, 'badgeName': _badgeNames[k]}, size: size);

  // .plan-hero: nền tím xanh có quầng hồng / vàng, gói hiện tại, thanh số người, bên phải bốn tích bay
  Widget _hero(Neo n, Map d, bool art) {
    final c = d['company'] as Map;
    final cur = _plansMap[c['plan']] as Map;
    final used = d['members'] as int;
    final max = cur['maxMembers'] as int?;
    final pct = max == null ? .12 : (used / max).clamp(0.0, 1.0);
    const white = Colors.white;
    Widget at(double l, double t, Widget w, [double deg = 0]) => Positioned(left: l, top: t, child: Transform.rotate(angle: deg * pi / 180, child: w));
    return Container(
      constraints: const BoxConstraints(minHeight: 230),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(begin: Alignment(-1, -.6), end: Alignment(1, .6), colors: [Color(0xFF2B2FD6), Color(0xFF6A3CE8), Color(0xFFB03BD9)], stops: [0, .55, 1]),
      ),
      child: Stack(children: [
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(gradient: RadialGradient(center: Alignment.topRight, radius: 1.3, colors: [Color(0xFFFF6A9A), Color(0x00FF6A9A)], stops: [0, .45])),
          ),
        ),
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(gradient: RadialGradient(center: Alignment(.4, 1), radius: .9, colors: [Color(0xFFF5C400), Color(0x00F5C400)], stops: [0, .4])),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 30),
          child: Row(children: [
            Expanded(
              child: DefaultTextStyle.merge(
                style: const TextStyle(color: white),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Opacity(
                    opacity: .9,
                    child: Row(mainAxisSize: MainAxisSize.min, children: const [
                      NeoIcon('sparkle', size: 16, color: white),
                      SizedBox(width: 6),
                      Text('GÓI HIỆN TẠI', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: .96)),
                    ]),
                  ),
                  const SizedBox(height: 6),
                  Text('${cur['name']}', style: const TextStyle(fontSize: 38, fontWeight: FontWeight.w700, height: 1.1)),
                  const SizedBox(height: 4),
                  Text('$used người đang dùng${max != null ? ' trên tối đa $max' : ' · không giới hạn'}', style: TextStyle(color: white.withValues(alpha: .92))),
                  // .ph-bar
                  Container(
                    height: 10,
                    width: double.infinity,
                    margin: const EdgeInsets.symmetric(vertical: 12),
                    constraints: const BoxConstraints(maxWidth: 380),
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(color: white.withValues(alpha: .25), borderRadius: BorderRadius.circular(5)),
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: pct,
                      child: DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(5), gradient: const LinearGradient(colors: [Color(0xFFFFE58A), white]))),
                    ),
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: Text(
                      s.me['isAdmin'] == true
                          ? 'Nâng gói bằng chuyển khoản VietQR ở mục Thanh toán gói bên dưới. Gói được kích hoạt khi NeoBusiness xác nhận đã nhận tiền.'
                          : 'Quản trị viên công ty đổi được gói ở trang này.',
                      style: TextStyle(fontSize: 12, color: white.withValues(alpha: .75)),
                    ),
                  ),
                ]),
              ),
            ),
            if (art) ...[
              const SizedBox(width: 20),
              // .ph-art: 300×200
              SizedBox(
                width: 300,
                height: 200,
                child: Stack(clipBehavior: Clip.none, children: [
                  Positioned(left: 60, top: 10, child: Container(width: 180, height: 180, decoration: const BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [Color(0x47FFFFFF), Color(0x00FFFFFF)], stops: [0, .65])))),
                  Positioned(left: 0, top: 110, child: Container(width: 90, height: 90, decoration: const BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [Color(0x59FFE68C), Color(0x00FFE68C)], stops: [0, .65])))),
                  at(10, 20, _badgeIcon('blue', 58), 8),
                  at(90, 40, _badgeIcon('gold', 96), -6),
                  at(210, 16, _badgeIcon('red', 50), -10),
                  at(220, 130, _badgeIcon('grey', 40), 6),
                  at(60, 150, const _Spark(18)),
                  at(190, 100, const _Spark(12)),
                  at(270, 80, const _Spark(14)),
                ]),
              ),
            ],
          ]),
        ),
      ]),
    );
  }

  void _choose(String k) {
    if (k == 'free') return adminToast(context, 'Hết hạn gói đang dùng là công ty tự về gói Miễn phí.');
    final ctx = _billKey.currentContext;
    if (ctx == null) return adminToast(context, 'Chỉ quản trị viên công ty nâng được gói.');
    setState(() => _bplan = k);
    Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 400));
  }

  Widget _plans(Neo n, Map d) {
    final c = d['company'] as Map;
    final prices = (d['prices'] ?? {}) as Map;
    return plansGrid(context, [
      for (final e in _plansMap.entries)
        Builder(builder: (context) {
          final k = e.key as String, p = e.value as Map;
          final look = planLook[k] ?? planLook['free']!;
          final gold = k == 'premium';
          final cur = k == c['plan'];
          final lim = p['maxMembers'] != null ? 'Tối đa ${p['maxMembers']} người' : 'Không giới hạn người';
          final bs = (p['badges'] as List).cast<String>();
          return PlanCard(
            name: '${p['name']}',
            icon: look.$1,
            tag: cur ? 'Đang dùng' : look.$4,
            limit: lim,
            colors: (look.$2, look.$3),
            gold: gold,
            cur: cur,
            price: k == 'free' ? 0 : (prices[k] ?? 0) as num,
            badges: bs.isEmpty
                ? Text('Chưa có tích', style: TextStyle(color: n.faint, fontSize: 12))
                : Row(mainAxisSize: MainAxisSize.min, children: [for (final (i, b) in bs.indexed) ...[if (i > 0) const SizedBox(width: 6), _badgeIcon(b, 22)]]),
            features: ((p['features'] ?? [lim]) as List).cast<String>(),
            footer: cur ? const CurBtn('Gói hiện tại') : gold ? _GoldBtn('Chọn ${p['name']}', () => _choose(k)) : Btn('Chọn ${p['name']}', onTap: () => _choose(k)),
          );
        }),
    ]);
  }

  // .bshow: bốn thẻ tích (≤900px: hai cột)
  Widget _badges(Neo n, Map d, double vw) {
    const tint = {'gold': Color(0x2EF5C400), 'blue': Color(0x291D9BF0), 'red': Color(0x29E8192F), 'grey': Color(0x299CA6B4)};
    final cards = [
      for (final k in ['gold', 'blue', 'red', 'grey'])
        Container(
          padding: const EdgeInsets.fromLTRB(12, 20, 12, 20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: n.line),
            gradient: RadialGradient(center: Alignment.topCenter, radius: 1, colors: [tint[k]!, tint[k]!.withValues(alpha: 0)], stops: const [0, .7]),
          ),
          child: Column(children: [
            _badgeIcon(k, 56),
            const SizedBox(height: 6),
            Text('${_badgeNames[k]}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const SizedBox(height: 6),
            ConstrainedBox(constraints: const BoxConstraints(minHeight: 32), child: Text(badgeInfo[k]!, textAlign: TextAlign.center, style: TextStyle(color: n.mut, fontSize: 12))),
            const SizedBox(height: 6),
            FittedBox(fit: BoxFit.scaleDown, child: WChip('Gói ${_plansMap.values.where((p) => (p['badges'] as List).contains(k)).map((p) => p['name']).join(', ')}')),
          ]),
        ),
    ];
    final cols = vw <= 900 ? 2 : 4;
    return WPanel(title: 'Bốn loại tích xác minh', titleGap: 4, children: [
      Text(
        'Tích hiện cạnh tên công ty ở mọi nơi trên NeoBusiness để chống giả mạo. Hai công ty cùng đã xác minh thì một nhân viên dùng chung được một tài khoản cho cả hai.',
        style: TextStyle(color: n.mut),
      ),
      const SizedBox(height: 14),
      for (var i = 0; i < cards.length; i += cols) ...[
        if (i > 0) const SizedBox(height: 12),
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (var j = i; j < i + cols; j++) ...[if (j > i) const SizedBox(width: 12), Expanded(child: cards[j])]]),
        ),
      ],
    ]);
  }

  Widget _verify(Neo n, Map d) {
    final c = d['company'] as Map;
    final allowed = ((_plansMap[c['plan']] as Map)['badges'] as List).cast<String>();
    final st = c['verifyStatus'];
    final step = st == 'verified' ? 3 : st == 'pending' ? 2 : 1;
    final req = (d['request'] ?? {}) as Map;
    // .vlock / .vdone / .vpend
    Widget box(Widget lead, String title, String body, {bool done = false, double size = 15}) => Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: n.card2,
        borderRadius: BorderRadius.circular(14),
        gradient: done ? LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Neo.mix(n.good, .12, n.card2), n.card2]) : null,
      ),
      child: Row(children: [
        lead,
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(fontWeight: FontWeight.w700, fontSize: size)),
            const SizedBox(height: 4),
            Text(body, style: TextStyle(color: n.mut)),
          ]),
        ),
      ]),
    );
    Widget field(String k, String label, {TextInputType? kb}) => webField(
      context,
      label,
      top: 10,
      TextField(controller: _v[k], keyboardType: kb, style: const TextStyle(fontSize: 16), decoration: const InputDecoration(contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 10))),
    );
    Widget row(List<Widget> fs) => LayoutBuilder(
      builder: (context, c) => c.maxWidth < fs.length * 192
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: fs)
          : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final (i, f) in fs.indexed) ...[if (i > 0) const SizedBox(width: 12), Expanded(child: f)]]),
    );
    final Widget body;
    if (allowed.isEmpty) {
      body = box(
        NeoIcon('lock', size: 22, color: n.tx),
        'Gói Miễn phí chưa có xác minh',
        'Gói Khởi nghiệp được xin tích Xám, gói Doanh nghiệp tích Xanh, gói Cao cấp tích Vàng, Xanh, Đỏ hoặc Xám. Tích giúp nhân viên và đối tác nhận ra đúng công ty, tránh tài khoản giả mạo.',
      );
    } else if (st == 'verified') {
      body = box(VerifiedBadge(c, size: 64), 'Đã xác minh · ${c['badgeName']}', 'Tên "${c['name']}" được khoá: công ty khác không đăng ký trùng tên này được.', done: true, size: 18);
    } else if (st == 'pending') {
      body = box(
        SizedBox.square(dimension: 36, child: CircularProgressIndicator(strokeWidth: 4, color: n.acc, backgroundColor: n.line)),
        'Đang chờ duyệt',
        'Gửi lúc ${req['at'] is int ? hrWhen(req['at'] as int) : ''}: ${req['legalName'] ?? ''} · MST ${req['taxCode'] ?? ''} · xin tích ${_badgeNames[req['badge']] ?? ''}. Đội ngũ NeoBusiness đối chiếu với Cổng thông tin quốc gia về đăng ký doanh nghiệp rồi phản hồi.',
      );
    } else {
      final badge = allowed.contains(_badge) ? _badge! : allowed.first;
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (st == 'rejected' || '${d['note'] ?? ''}'.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('${st == 'rejected' ? 'Yêu cầu trước bị từ chối' : 'Ghi chú'}: ${d['note'] ?? ''}', style: TextStyle(color: n.bad, fontSize: 14, fontWeight: FontWeight.w600)),
          ),
        field('legalName', 'Tên doanh nghiệp / cơ quan theo đăng ký'),
        row([field('taxCode', 'Mã số thuế (hoặc mã số đơn vị)', kb: TextInputType.number), field('legalRep', 'Người đại diện theo pháp luật')]),
        webField(
          context,
          'Loại tích đăng ký',
          top: 10,
          // .bpick: lưới thẻ chọn tích (tối thiểu 220 mỗi thẻ)
          LayoutBuilder(builder: (context, cs) {
            final cols = ((cs.maxWidth + 8) / 228).floor().clamp(1, 9);
            final w = (cs.maxWidth - 8 * (cols - 1)) / cols;
            return Wrap(spacing: 8, runSpacing: 8, children: [
              for (final k in allowed)
                SizedBox(
                  width: w,
                  child: GestureDetector(
                    onTap: () => setState(() => _badge = k),
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: k == badge ? n.acc.withValues(alpha: .08) : null,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: k == badge ? n.acc : n.line, width: 2),
                        ),
                        child: Row(children: [
                          _badgeIcon(k, 30),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('${_badgeNames[k]}', style: const TextStyle(fontWeight: FontWeight.w700)),
                              Text(badgeInfo[k]!, style: TextStyle(color: n.mut, fontSize: 12)),
                            ]),
                          ),
                        ]),
                      ),
                    ),
                  ),
                ),
            ]);
          }),
        ),
        row([
          field('contactEmail', 'Email liên hệ (nên dùng tên miền công ty)', kb: TextInputType.emailAddress),
          field('phone', 'Số điện thoại', kb: TextInputType.phone),
          field('website', 'Website', kb: TextInputType.url),
        ]),
        field('note', 'Ghi chú cho đội xác minh'),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: Btn.primary(
            'Gửi yêu cầu xác minh',
            height: 44,
            onTap: () => _run(() => s.api.post('/api/company/verification', {for (final e in _v.entries) e.key: e.value.text.trim(), 'badge': badge}), 'Đã gửi yêu cầu xác minh'),
          ),
        ),
      ]);
    }
    // ol.stepper
    final steps = ['Gửi hồ sơ', 'NeoBusiness đối chiếu', 'Nhận tích'];
    return WPanel(title: 'Xác minh doanh nghiệp', titleGap: 4, children: [
      Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 18),
        child: Row(children: [
          for (final (i, t) in steps.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: Row(children: [
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i + 1 < step ? n.good : i + 1 == step ? n.acc : n.card2,
                    boxShadow: i + 1 == step ? [BoxShadow(color: n.acc.withValues(alpha: .25), spreadRadius: 4)] : null,
                  ),
                  child: i + 1 < step
                      ? const NeoIcon('check', size: 14, color: Colors.white)
                      : Text('${i + 1}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: i + 1 == step ? Colors.white : n.mut)),
                ),
                const SizedBox(width: 8),
                Flexible(child: Text(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: i + 1 < step ? n.good : i + 1 == step ? n.tx : n.faint))),
                if (i < steps.length - 1) ...[
                  const SizedBox(width: 8),
                  Expanded(child: Container(height: 2, margin: const EdgeInsets.symmetric(horizontal: 4), color: i + 1 < step ? n.good : n.line)),
                ],
              ]),
            ),
          ],
        ]),
      ),
      body,
    ]);
  }

  // ---- thanh toán chuyển khoản VietQR (drawBilling của web, section.panel.billing)
  Widget _billing(Neo n, Map b, bool wide) {
    final orders = ((b['orders'] ?? []) as List).cast<Map>();
    final pend = orders.where((o) => o['status'] == 'pending').firstOrNull;
    final exp = b['expiresAt'] as int?;
    final days = exp == null ? null : ((exp - DateTime.now().millisecondsSinceEpoch) / 86400000).ceil();
    final prices = b['prices'] as Map, disc = b['discounts'] as Map;
    final bank = b['bank'] as Map?;
    num total() => ((prices[_bplan] as num) * _bmonths * (disc['$_bmonths'] as num) / 1000).round() * 1000;
    final history = orders.where((o) => o != pend).take(10).toList();
    const names = {'starter': 'Khởi nghiệp', 'business': 'Doanh nghiệp', 'premium': 'Cao cấp'};
    // .bill-p / .bill-m: ô chọn viền --line, đang chọn viền đỏ + quầng
    Widget opt(bool on, VoidCallback tap, Widget left, Widget right) => GestureDetector(
      onTap: tap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: on ? Neo.mix(n.acc, .08, n.card) : n.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: on ? n.acc : n.line),
            boxShadow: on ? [BoxShadow(color: n.acc.withValues(alpha: .22), spreadRadius: 3)] : null,
          ),
          child: Row(children: [Expanded(child: left), right]),
        ),
      ),
    );
    final warn = days != null && days <= 7;
    final wc = warn ? warnOf(context) : n.bad;
    final grid = bank == null
        ? Text('Nền tảng chưa cài tài khoản nhận tiền. Liên hệ NeoBusiness để nâng gói.', style: TextStyle(color: n.mut))
        : Builder(builder: (context) {
            final plans = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (i, k) in paidPlans.indexed) ...[
                if (i > 0) const SizedBox(height: 8),
                opt(_bplan == k, () => setState(() => _bplan = k), Text(names[k]!, style: const TextStyle(fontWeight: FontWeight.w700)), Text('${vnd(prices[k] as num)}/tháng', style: TextStyle(color: n.mut))),
              ],
            ]);
            final months = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (i, m) in [1, 3, 6, 12].indexed) ...[
                if (i > 0) const SizedBox(height: 8),
                opt(
                  _bmonths == m,
                  () => setState(() => _bmonths = m),
                  Text('$m tháng'),
                  (disc['$m'] as num) < 1
                      ? Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(color: n.good.withValues(alpha: .14), borderRadius: BorderRadius.circular(6)),
                          child: Text('−${((1 - (disc['$m'] as num)) * 100).round()}%', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: n.good)),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ]);
            final sum = Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(14)),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('Tổng thanh toán', style: TextStyle(color: n.mut, fontSize: 13)),
                const SizedBox(height: 8),
                Text(vnd(total()), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Btn.primary('Tạo mã chuyển khoản', icon: 'qr', onTap: () => _run(() => s.api.post('/api/billing/orders', {'plan': _bplan, 'months': _bmonths}), 'Đã tạo mã chuyển khoản')),
              ]),
            );
            return wide
                ? IntrinsicHeight(
                    child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Expanded(flex: 14, child: plans),
                      const SizedBox(width: 14),
                      Expanded(flex: 10, child: months),
                      const SizedBox(width: 14),
                      Expanded(flex: 9, child: ConstrainedBox(constraints: const BoxConstraints(minWidth: 200), child: sum)),
                    ]),
                  )
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [plans, const SizedBox(height: 14), months, const SizedBox(height: 14), sum]);
          });
    return WPanel(title: 'Thanh toán gói', icon: 'plan', titleGap: 4, children: [
      if (exp != null)
        // .em-banner(.warn)
        Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: Neo.mix(wc, warn ? .13 : .12, n.card2),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: wc.withValues(alpha: warn ? .4 : .35)),
          ),
          child: Row(children: [
            NeoIcon(warn ? 'alert' : 'calendar', size: 16, color: wc),
            const SizedBox(width: 10),
            Expanded(
              child: Text.rich(
                TextSpan(children: [
                  const TextSpan(text: 'Gói '),
                  TextSpan(text: '${s.company['planName'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                  const TextSpan(text: ' có hạn đến '),
                  TextSpan(text: hrDate(exp), style: const TextStyle(fontWeight: FontWeight.w700)),
                  TextSpan(text: ' (còn $days ngày). Hết hạn sẽ tự về gói Miễn phí; gia hạn trước để không gián đoạn.'),
                ]),
                style: TextStyle(fontSize: 13, color: n.tx),
              ),
            ),
          ]),
        ),
      grid,
      if (pend != null) ...[_sub(n, 'Đơn đang chờ'), _order(n, pend, bank)],
      if (history.isNotEmpty) ...[
        _sub(n, 'Lịch sử thanh toán'),
        for (final (i, o) in history.indexed)
          Container(
            margin: EdgeInsets.only(top: i > 0 ? 4 : 0),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              WChip(o['status'] == 'paid' ? 'Đã thanh toán' : 'Đã huỷ', tone: o['status'] == 'paid' ? 'good' : 'bad'),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: '${o['planName']} · ${o['months']} tháng · '),
                    TextSpan(text: vnd(o['amount'] as num), style: const TextStyle(fontWeight: FontWeight.w700)),
                    TextSpan(text: ' · ${o['code']} · ${hrDate(o['at'] as int)}${'${o['note'] ?? ''}'.isNotEmpty ? ' · ${o['note']}' : ''}'),
                  ]),
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ]),
          ),
      ],
    ]);
  }

  // .sub-h: 11/800 chữ hoa --faint, cách trên 12 dưới 6
  Widget _sub(Neo n, String t) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 6),
    child: Text(t.toUpperCase(), style: TextStyle(color: n.faint, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: .66)),
  );

  // .order: mã VietQR 210 bên trái, bảng thông tin bên phải
  Widget _order(Neo n, Map o, Map? bank) {
    Widget copy(String v, String what) => Ib('copy', size: 24, iconSize: 13, tip: 'Chép $what', onTap: () async {
      await Clipboard.setData(ClipboardData(text: v));
      if (mounted) adminToast(context, 'Đã chép');
    });
    Widget row(String k, Widget v) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        SizedBox(width: 110, child: Text(k, style: TextStyle(color: n.mut, fontSize: 14))),
        Expanded(child: Align(alignment: Alignment.centerLeft, child: v)),
      ]),
    );
    const bold = TextStyle(fontWeight: FontWeight.w700, fontSize: 14);
    const mono = TextStyle(fontWeight: FontWeight.w700, fontFamily: 'monospace', fontSize: 14);
    final info = ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 240),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        row('Ngân hàng', Text('${bank?['bankName'] ?? ''}', style: bold)),
        row('Số tài khoản', Row(mainAxisSize: MainAxisSize.min, children: [SelectableText('${bank?['account'] ?? ''}', style: mono), const SizedBox(width: 4), copy('${bank?['account'] ?? ''}', 'số tài khoản')])),
        row('Chủ tài khoản', Text('${bank?['name'] ?? ''}', style: const TextStyle(fontSize: 14))),
        row('Số tiền', Text(vnd(o['amount'] as num), style: bold)),
        row(
          'Nội dung',
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(color: n.acc.withValues(alpha: .12), borderRadius: BorderRadius.circular(6)),
              child: SelectableText('${o['code']}', style: mono.copyWith(color: n.acct)),
            ),
            const SizedBox(width: 4),
            copy('${o['code']}', 'nội dung'),
          ]),
        ),
        const SizedBox(height: 8),
        Text.rich(
          TextSpan(children: [
            const TextSpan(text: 'Quét mã bằng ứng dụng ngân hàng (đã điền sẵn số tiền và nội dung). Gói '),
            TextSpan(text: '${o['planName']} ${o['months']} tháng', style: const TextStyle(fontWeight: FontWeight.w700)),
            const TextSpan(text: ' được kích hoạt sau khi NeoBusiness xác nhận đã nhận tiền, thường trong giờ làm việc.'),
          ]),
          style: TextStyle(color: n.mut, fontSize: 13),
        ),
        const SizedBox(height: 8),
        Btn('Huỷ đơn', small: true, onTap: () => _run(() => s.api.post('/api/billing/orders/${o['id']}/cancel'))),
      ]),
    );
    final qr = o['qr'] is String
        ? SizedBox(
            width: 210,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              QrView(o['qr'] as String, size: 210, pad: 6, radius: 12, label: 'Mã VietQR chuyển khoản'),
              const SizedBox(height: 6),
              Text('VietQR · NAPAS 247', style: TextStyle(color: n.mut, fontSize: 11, fontWeight: FontWeight.w700)),
            ]),
          )
        : null;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: n.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: n.line)),
      child: LayoutBuilder(
        builder: (context, c) => qr != null && c.maxWidth >= 210 + 18 + 240
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [qr, const SizedBox(width: 18), Expanded(child: info)])
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [?qr, if (qr != null) const SizedBox(height: 18), info]),
      ),
    );
  }
}

/// .btn.gold-btn của gói Cao cấp: nền vàng chuyển màu, chữ nâu đậm 800.
class _GoldBtn extends StatelessWidget {
  const _GoldBtn(this.label, this.onTap);
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.click,
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFE58A), Color(0xFFE0A800)]),
        ),
        child: Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Color(0xFF2A1D00))),
      ),
    ),
  );
}

/// .spark: ngôi sao vàng nhạt tô đặc.
class _Spark extends StatelessWidget {
  const _Spark(this.size);
  final double size;
  @override
  Widget build(BuildContext context) => SvgPicture.string(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="#FFF3B0">${neoIconPaths['sparkle']}</svg>',
    width: size,
    height: size,
  );
}
