import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'company_settings.dart';
import 'jobs.dart';
import 'requests.dart' show vnd;
import 'settings.dart';

// Giao diện từng gói (PLAN_LOOK của web) và bốn loại tích (BADGE_INFO).
const planLook = {
  'free': (Icons.favorite_outline, Color(0xFF64748B), Color(0xFF94A3B8), 'Bắt đầu'),
  'starter': (Icons.rocket_launch_outlined, Color(0xFF0E9F8F), Color(0xFF34D399), 'Công ty nhỏ'),
  'business': (Icons.business, Color(0xFF2F6BFF), Color(0xFF7C5CFF), 'Phổ biến'),
  'premium': (Icons.workspace_premium_outlined, Color(0xFF2A1D00), Color(0xFF7A5300), 'Cao cấp nhất'),
};
const badgeInfo = {'gold': 'Tập đoàn, tổng công ty lớn', 'blue': 'Doanh nghiệp vừa và lớn', 'red': 'Cơ quan, đơn vị nhà nước', 'grey': 'Công ty nhỏ, hộ kinh doanh, startup'};
const paidPlans = ['starter', 'business', 'premium'];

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
    return LayoutBuilder(
      builder: (context, c) {
        final pad = c.maxWidth >= 760 ? 24.0 : 14.0;
        final d = _d;
        return AbsorbPointer(
          absorbing: _busy,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              HrHeader(Icons.workspace_premium_outlined, 'Gói và xác minh', 'Gói đang dùng, giới hạn và tích xác minh doanh nghiệp', pad: pad),
              if (_busy) const LinearProgressIndicator(minHeight: 2) else const SizedBox(height: 2),
              Padding(
                padding: EdgeInsets.fromLTRB(pad, 14, pad, 0),
                child: _err != null
                    ? Text(_err!, style: TextStyle(color: n.bad))
                    : d == null
                    ? const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _hero(n, d, c.maxWidth >= 760),
                          const SizedBox(height: 16),
                          _plans(n, d, c.maxWidth),
                          const SizedBox(height: 16),
                          _badges(n, d),
                          const SizedBox(height: 16),
                          _verify(n, d),
                          if (_bill != null) ...[const SizedBox(height: 16), KeyedSubtree(key: _billKey, child: _billing(n, _bill!, c.maxWidth >= 760))],
                        ],
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Map get _plansMap => (_d!['plans'] as Map);
  Map get _badgeNames => (_d!['badges'] as Map);
  Widget _badgeIcon(String k, double size) => companyBadge({'badge': k, 'badgeName': _badgeNames[k]}, size);

  Widget _hero(Neo n, Map d, bool wide) {
    final c = d['company'] as Map;
    final cur = _plansMap[c['plan']] as Map;
    final used = d['members'] as int;
    final max = cur['maxMembers'] as int?;
    final pct = max == null ? .12 : (used / max).clamp(0.0, 1.0);
    final look = planLook[c['plan']] ?? planLook['free']!;
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(colors: [look.$2, look.$3], begin: Alignment.topLeft, end: Alignment.bottomRight),
      ),
      child: Row(
        children: [
          Expanded(
            child: DefaultTextStyle.merge(
              style: const TextStyle(color: Colors.white),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.auto_awesome, size: 16, color: Colors.white70),
                      SizedBox(width: 6),
                      Text('Gói hiện tại', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text('${cur['name']}', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: Colors.white)),
                  Text('$used người đang dùng${max != null ? ' trên tối đa $max' : ' · không giới hạn'}'),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(value: pct, minHeight: 8, color: Colors.white, backgroundColor: Colors.white24),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    s.me['isAdmin'] == true
                        ? 'Nâng gói bằng chuyển khoản VietQR ở mục Thanh toán gói bên dưới. Gói được kích hoạt khi NeoBusiness xác nhận đã nhận tiền.'
                        : 'Quản trị viên công ty đổi được gói ở trang này.',
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
          if (wide) ...[
            const SizedBox(width: 20),
            Wrap(
              direction: Axis.vertical,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              children: [_badgeIcon('gold', 72), Row(mainAxisSize: MainAxisSize.min, children: [_badgeIcon('blue', 44), _badgeIcon('red', 38), _badgeIcon('grey', 32)])],
            ),
          ],
        ],
      ),
    );
  }

  void _choose(String k) {
    if (k == 'free') return adminToast(context, 'Hết hạn gói đang dùng là công ty tự về gói Miễn phí.');
    final ctx = _billKey.currentContext;
    if (ctx == null) return adminToast(context, 'Chỉ quản trị viên công ty nâng được gói.');
    setState(() => _bplan = k);
    Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 400));
  }

  Widget _plans(Neo n, Map d, double w) {
    final c = d['company'] as Map;
    final prices = (d['prices'] ?? {}) as Map;
    final cols = w >= 1100 ? 4 : w >= 600 ? 2 : 1;
    final cardW = (w - (w >= 760 ? 48 : 28) - (cols - 1) * 12) / cols;
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final e in _plansMap.entries)
          SizedBox(
            width: cardW,
            child: Builder(
              builder: (context) {
                final k = e.key as String, p = e.value as Map;
                final look = planLook[k] ?? planLook['free']!;
                final cur = k == c['plan'];
                final lim = p['maxMembers'] != null ? 'Tối đa ${p['maxMembers']} người' : 'Không giới hạn người';
                final feats = ((p['features'] ?? [lim]) as List).cast<String>();
                return Material(
                  color: n.card,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: cur ? n.acc : n.line, width: cur ? 2 : 1),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(gradient: LinearGradient(colors: [look.$2, look.$3])),
                        child: DefaultTextStyle.merge(
                          style: const TextStyle(color: Colors.white),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(look.$1, color: Colors.white, size: 26),
                                  const Spacer(),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(20)),
                                    child: Text(cur ? 'Đang dùng' : look.$4, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text('${p['name']}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                              Text(lim, style: const TextStyle(color: Colors.white70, fontSize: 13)),
                            ],
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(text: k == 'free' ? '0 đ' : vnd((prices[k] ?? 0) as num)),
                                  if (k != 'free') TextSpan(text: '/tháng', style: TextStyle(fontSize: 13, color: n.mut, fontWeight: FontWeight.w500)),
                                ],
                              ),
                              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 2,
                              children: (p['badges'] as List).isEmpty ? [Text('Chưa có tích', style: TextStyle(color: n.faint, fontSize: 12))] : [for (final b in p['badges'] as List) _badgeIcon('$b', 22)],
                            ),
                            const SizedBox(height: 8),
                            for (final f in feats)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(Icons.check, size: 16, color: n.good),
                                    const SizedBox(width: 6),
                                    Expanded(child: Text(f, style: const TextStyle(fontSize: 13.5))),
                                  ],
                                ),
                              ),
                            const SizedBox(height: 10),
                            SizedBox(
                              width: double.infinity,
                              child: cur
                                  ? OutlinedButton.icon(onPressed: null, icon: const Icon(Icons.check, size: 16), label: const Text('Gói hiện tại'))
                                  : FilledButton(onPressed: () => _choose(k), child: Text('Chọn ${p['name']}')),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _badges(Neo n, Map d) => AdminPanel(
    'Bốn loại tích xác minh',
    note: 'Tích hiện cạnh tên công ty ở mọi nơi trên NeoBusiness để chống giả mạo. Hai công ty cùng đã xác minh thì một nhân viên dùng chung được một tài khoản cho cả hai.',
    children: [
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final k in ['gold', 'blue', 'red', 'grey'])
            Container(
              width: 200,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(12)),
              child: Column(
                children: [
                  _badgeIcon(k, 48),
                  const SizedBox(height: 6),
                  Text('${_badgeNames[k]}', style: const TextStyle(fontWeight: FontWeight.w800)),
                  Text(badgeInfo[k]!, textAlign: TextAlign.center, style: TextStyle(color: n.mut, fontSize: 12)),
                  const SizedBox(height: 6),
                  HrChip('Gói ${_plansMap.values.where((p) => (p['badges'] as List).contains(k)).map((p) => p['name']).join(', ')}'),
                ],
              ),
            ),
        ],
      ),
    ],
  );

  Widget _verify(Neo n, Map d) {
    final c = d['company'] as Map;
    final allowed = ((_plansMap[c['plan']] as Map)['badges'] as List).cast<String>();
    final st = c['verifyStatus'];
    final step = st == 'verified' ? 3 : st == 'pending' ? 2 : 1;
    final req = (d['request'] ?? {}) as Map;
    Widget box(Widget lead, String title, String body) => Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(12)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          lead,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                const SizedBox(height: 4),
                Text(body, style: TextStyle(color: n.mut)),
              ],
            ),
          ),
        ],
      ),
    );
    Widget field(String k, String label, {TextInputType? kb}) => TextField(
      controller: _v[k],
      keyboardType: kb,
      decoration: InputDecoration(labelText: label),
    );
    final Widget body;
    if (allowed.isEmpty) {
      body = box(
        Icon(Icons.lock_outline, color: n.mut),
        'Gói Miễn phí chưa có xác minh',
        'Gói Khởi nghiệp được xin tích Xám, gói Doanh nghiệp tích Xanh, gói Cao cấp tích Vàng, Xanh, Đỏ hoặc Xám. Tích giúp nhân viên và đối tác nhận ra đúng công ty, tránh tài khoản giả mạo.',
      );
    } else if (st == 'verified') {
      body = box(companyBadge(c, 56), 'Đã xác minh · ${c['badgeName']}', 'Tên "${c['name']}" được khoá: công ty khác không đăng ký trùng tên này được.');
    } else if (st == 'pending') {
      body = box(
        const SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 3)),
        'Đang chờ duyệt',
        'Gửi lúc ${req['at'] is int ? hrWhen(req['at'] as int) : ''}: ${req['legalName'] ?? ''} · MST ${req['taxCode'] ?? ''} · xin tích ${_badgeNames[req['badge']] ?? ''}. Đội ngũ NeoBusiness đối chiếu với Cổng thông tin quốc gia về đăng ký doanh nghiệp rồi phản hồi.',
      );
    } else {
      final badge = allowed.contains(_badge) ? _badge! : allowed.first;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (st == 'rejected' || '${d['note'] ?? ''}'.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text('${st == 'rejected' ? 'Yêu cầu trước bị từ chối' : 'Ghi chú'}: ${d['note'] ?? ''}', style: TextStyle(color: n.bad)),
            ),
          field('legalName', 'Tên doanh nghiệp / cơ quan theo đăng ký'),
          const SizedBox(height: 10),
          panelPair(false, field('taxCode', 'Mã số thuế (hoặc mã số đơn vị)', kb: TextInputType.number), field('legalRep', 'Người đại diện theo pháp luật')),
          const SizedBox(height: 12),
          Text('Loại tích đăng ký', style: TextStyle(color: n.mut, fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          for (final k in allowed)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              selected: k == badge,
              selectedTileColor: n.acc.withValues(alpha: .08),
              onTap: () => setState(() => _badge = k),
              leading: _badgeIcon(k, 28),
              title: Text('${_badgeNames[k]}', style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(badgeInfo[k]!),
              trailing: Icon(k == badge ? Icons.radio_button_checked : Icons.radio_button_off, color: k == badge ? n.acc : n.faint),
            ),
          const SizedBox(height: 12),
          field('contactEmail', 'Email liên hệ (nên dùng tên miền công ty)', kb: TextInputType.emailAddress),
          const SizedBox(height: 10),
          field('phone', 'Số điện thoại', kb: TextInputType.phone),
          const SizedBox(height: 10),
          field('website', 'Website', kb: TextInputType.url),
          const SizedBox(height: 10),
          field('note', 'Ghi chú cho đội xác minh'),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              onPressed: () => _run(() => s.api.post('/api/company/verification', {for (final e in _v.entries) e.key: e.value.text.trim(), 'badge': badge}), 'Đã gửi yêu cầu xác minh'),
              child: const Text('Gửi yêu cầu xác minh'),
            ),
          ),
        ],
      );
    }
    return AdminPanel(
      'Xác minh doanh nghiệp',
      children: [
        Wrap(
          spacing: 18,
          runSpacing: 8,
          children: [
            for (final (i, t) in ['Gửi hồ sơ', 'NeoBusiness đối chiếu', 'Nhận tích'].indexed)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 12,
                    backgroundColor: i + 1 < step ? n.good : i + 1 == step ? n.acc : n.card2,
                    child: i + 1 < step ? const Icon(Icons.check, size: 14, color: Colors.white) : Text('${i + 1}', style: TextStyle(fontSize: 12, color: i + 1 == step ? Colors.white : n.mut)),
                  ),
                  const SizedBox(width: 6),
                  Flexible(child: Text(t, style: TextStyle(fontWeight: i + 1 == step ? FontWeight.w800 : FontWeight.w500))),
                ],
              ),
          ],
        ),
        const SizedBox(height: 14),
        body,
      ],
    );
  }

  // ---- thanh toán chuyển khoản VietQR (drawBilling của web)
  Widget _billing(Neo n, Map b, bool wide) {
    final orders = ((b['orders'] ?? []) as List).cast<Map>();
    final pend = orders.where((o) => o['status'] == 'pending').firstOrNull;
    final exp = b['expiresAt'] as int?;
    final days = exp == null ? null : ((exp - DateTime.now().millisecondsSinceEpoch) / 86400000).ceil();
    final prices = b['prices'] as Map, disc = b['discounts'] as Map;
    final bank = b['bank'] as Map?;
    num total() => ((prices[_bplan] as num) * _bmonths * (disc['$_bmonths'] as num) / 1000).round() * 1000;
    final history = orders.where((o) => o != pend).take(10).toList();
    return AdminPanel(
      'Thanh toán gói',
      icon: Icons.workspace_premium_outlined,
      children: [
        if (exp != null)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: (days! <= 7 ? hrWarn(context) : n.acc).withValues(alpha: .12), borderRadius: BorderRadius.circular(10)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(days <= 7 ? Icons.warning_amber : Icons.calendar_month_outlined, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Gói ${s.company['planName'] ?? ''} có hạn đến ${hrDate(exp)} (còn $days ngày). Hết hạn sẽ tự về gói Miễn phí; gia hạn trước để không gián đoạn.',
                  ),
                ),
              ],
            ),
          ),
        if (bank == null)
          Text('Nền tảng chưa cài tài khoản nhận tiền. Liên hệ NeoBusiness để nâng gói.', style: TextStyle(color: n.mut))
        else ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final k in paidPlans)
                ChoiceChip(
                  selected: _bplan == k,
                  onSelected: (_) => setState(() => _bplan = k),
                  label: Text('${(_plansMap[k] as Map)['name']} · ${vnd(prices[k] as num)}/tháng'),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in [1, 3, 6, 12])
                ChoiceChip(
                  selected: _bmonths == m,
                  onSelected: (_) => setState(() => _bmonths = m),
                  label: Text('$m tháng${(disc['$m'] as num) < 1 ? ' −${((1 - (disc['$m'] as num)) * 100).round()}%' : ''}'),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 16,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Tổng thanh toán', style: TextStyle(color: n.mut, fontSize: 12)),
                  Text(vnd(total()), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                ],
              ),
              FilledButton.icon(
                onPressed: () => _run(() => s.api.post('/api/billing/orders', {'plan': _bplan, 'months': _bmonths}), 'Đã tạo mã chuyển khoản'),
                icon: const Icon(Icons.qr_code_2, size: 18),
                label: const Text('Tạo mã chuyển khoản'),
              ),
            ],
          ),
        ],
        if (pend != null) ...[const SizedBox(height: 16), _sub(n, 'Đơn đang chờ'), _order(n, pend, bank, wide)],
        if (history.isNotEmpty) ...[
          const SizedBox(height: 16),
          _sub(n, 'Lịch sử thanh toán'),
          for (final o in history)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  HrChip(o['status'] == 'paid' ? 'Đã thanh toán' : 'Đã huỷ', tone: o['status'] == 'paid' ? 'good' : 'bad'),
                  Text(
                    '${o['planName']} · ${o['months']} tháng · ${vnd(o['amount'] as num)} · ${o['code']} · ${hrDate(o['at'] as int)}${'${o['note'] ?? ''}'.isNotEmpty ? ' · ${o['note']}' : ''}',
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  Widget _sub(Neo n, String t) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(t.toUpperCase(), style: TextStyle(color: n.mut, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: .5)),
  );

  Widget _order(Neo n, Map o, Map? bank, bool wide) {
    Widget copy(String v, String what) => IconButton(
      tooltip: 'Chép $what',
      visualDensity: VisualDensity.compact,
      onPressed: () async {
        await Clipboard.setData(ClipboardData(text: v));
        if (mounted) adminToast(context, 'Đã chép');
      },
      icon: const Icon(Icons.copy, size: 15),
    );
    Widget row(String k, Widget v) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          SizedBox(width: 110, child: Text(k, style: TextStyle(color: n.mut))),
          Expanded(child: v),
        ],
      ),
    );
    const bold = TextStyle(fontWeight: FontWeight.w700);
    const mono = TextStyle(fontWeight: FontWeight.w700, fontFamily: 'monospace');
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        row('Ngân hàng', Text('${bank?['bankName'] ?? ''}', style: bold)),
        row('Số tài khoản', Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [SelectableText('${bank?['account'] ?? ''}', style: mono), copy('${bank?['account'] ?? ''}', 'số tài khoản')])),
        row('Chủ tài khoản', Text('${bank?['name'] ?? ''}')),
        row('Số tiền', Text(vnd(o['amount'] as num), style: bold)),
        row('Nội dung', Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [SelectableText('${o['code']}', style: mono.copyWith(color: n.acct)), copy('${o['code']}', 'nội dung')])),
        const SizedBox(height: 6),
        Text(
          'Quét mã bằng ứng dụng ngân hàng (đã điền sẵn số tiền và nội dung). Gói ${o['planName']} ${o['months']} tháng được kích hoạt sau khi NeoBusiness xác nhận đã nhận tiền, thường trong giờ làm việc.',
          style: TextStyle(color: n.mut, fontSize: 13),
        ),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: () => _run(() => s.api.post('/api/billing/orders/${o['id']}/cancel')), child: const Text('Huỷ đơn')),
      ],
    );
    final qr = o['qr'] is String
        ? Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              QrView(o['qr'] as String, size: 200, label: 'Mã VietQR chuyển khoản'),
              const SizedBox(height: 4),
              Text('VietQR · NAPAS 247', style: TextStyle(color: n.faint, fontSize: 12)),
            ],
          )
        : const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(12)),
      child: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                qr,
                const SizedBox(width: 18),
                Expanded(child: info),
              ],
            )
          : Column(children: [qr, const SizedBox(height: 12), info]),
    );
  }
}

