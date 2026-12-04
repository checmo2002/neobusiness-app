import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api.dart';
import '../prefs.dart';
import '../voice.dart';
import '../sfx.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart';
import 'company_settings.dart';
import 'jobs.dart';

// ---------------------------------------------------------------- dùng chung với plan.dart / platform.dart

/// Mã QR vẽ bằng Dart thuần (gói qr): nền trắng, viền trắng 2 ô như web.
class QrView extends StatelessWidget {
  const QrView(this.data, {super.key, this.size = 200, this.label});
  final String data;
  final double size;
  final String? label;
  @override
  Widget build(BuildContext context) {
    final img = QrImage(QrCode(payload: QrPayload.fromString(data), errorCorrectLevel: QrErrorCorrectLevel.medium));
    return Semantics(
      image: true,
      label: label ?? 'Mã QR',
      child: Container(
        width: size,
        height: size,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
        child: CustomPaint(painter: _QrPainter(img)),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.img);
  final QrImage img;
  @override
  void paint(Canvas canvas, Size size) {
    final n = img.moduleCount;
    final cell = size.shortestSide / n;
    final p = Paint()..color = Colors.black;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (img.isDark(y, x)) canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell + .3, cell + .3), p);
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.img != img;
}

/// Dòng bật / tắt như .sw-row của web.
Widget swRow(BuildContext context, String title, String? note, bool value, ValueChanged<bool> onChanged) => SwitchListTile(
  contentPadding: EdgeInsets.zero,
  value: value,
  onChanged: onChanged,
  title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
  subtitle: note == null ? null : Text(note, style: TextStyle(color: context.neo.mut, fontSize: 12.5)),
);

/// Hai khung cạnh nhau trên màn rộng, chồng lên nhau trên điện thoại.
Widget panelPair(bool wide, Widget a, Widget b) => wide
    ? Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: a),
          const SizedBox(width: 16),
          Expanded(child: b),
        ],
      )
    : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, const SizedBox(height: 16), b]);

/// Chạy một lệnh gọi máy chủ, báo lỗi tiếng Việt bằng SnackBar. Trả về true khi xong.
Future<bool> tryApi(BuildContext context, Future<void> Function() f, [String? ok]) async {
  try {
    await f();
    if (context.mounted && ok != null) adminToast(context, ok);
    return true;
  } on ApiError catch (e) {
    if (context.mounted) adminToast(context, e.message, 7000);
  } catch (e) {
    if (context.mounted) adminToast(context, 'Có lỗi: $e', 7000);
  }
  return false;
}

// ---------------------------------------------------------------- Cài đặt người dùng

const settingsTabs = [
  ('profile', 'Hồ sơ', Icons.person_outline),
  ('voice', 'Giọng nói và video', Icons.mic_none),
  ('look', 'Giao diện và thông báo', Icons.palette_outlined),
  ('security', 'Bảo mật', Icons.shield_outlined),
  ('ai', 'Neox trên Claude', Icons.auto_awesome_outlined),
  ('privacy', 'Quyền riêng tư', Icons.lock_outline),
];

/// Bộ âm thanh hệ thống (THEMES của web).
const sfxThemes = {'bex': 'NeoBusiness (chuông pha lê)', 'soft': 'Nhẹ nhàng', 'retro': 'Cổ điển 8-bit'};

/// Cài đặt lưu trên máy (SharedPreferences). Khoá voice.* trùng với lib/voice.dart đang đọc.
const prefDefaults = <String, Object>{
  'voice.ns': true, 'voice.ec': true, 'voice.agc': true, 'voice.ai': true, 'voice.mirror': true, 'voice.joinTone': true, //
  'sound': true, 'notify': false, 'fs': 15, 'vol': 70, 'sfxTheme': 'bex',
};

/// Mục "Cài đặt người dùng" (view settings của web): hồ sơ, giọng nói và video, giao diện, bảo mật, Neox trên Claude, quyền riêng tư.
class SettingsPage extends StatefulWidget {
  const SettingsPage(this.store, {super.key, this.initialTab});
  final Store store;
  final String? initialTab;
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  Store get s => widget.store;
  late String _tab = settingsTabs.any((t) => t.$1 == widget.initialTab) ? widget.initialTab! : 'profile';
  SharedPreferences? _p;
  bool _busy = false;

  // hồ sơ
  final _name = TextEditingController(), _about = TextEditingController();
  String _meSig = '';
  // bảo mật
  final _cur = TextEditingController(), _next = TextEditingController(), _code = TextEditingController();
  Map? _tfa; // {secret, otpauth} khi đang bật
  // Neox trên Claude
  Map? _ai;
  String? _aiErr;
  final _sure = <Object>{};
  // quyền riêng tư
  final _delPw = TextEditingController(), _delOk = TextEditingController();
  // giọng nói và video
  List<MediaDeviceInfo> _devs = [];
  MediaStream? _mic;
  RTCPeerConnection? _la, _lb; // vòng lặp trên máy: đo mức micro và nghe lại giọng mình
  MediaStreamTrack? _echo;
  Timer? _meterT;
  double _level = 0;
  bool _monitor = false;
  MediaStream? _camS;
  RTCVideoRenderer? _camR;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _p = p);
    });
    s.addListener(_sync);
    _sync();
    if (_tab == 'ai') _loadAi();
    if (_tab == 'voice') _loadDevices();
  }

  @override
  void dispose() {
    s.removeListener(_sync);
    _micStop();
    _camStop();
    for (final c in [_name, _about, _cur, _next, _code, _delPw, _delOk]) {
      c.dispose();
    }
    super.dispose();
  }

  void _sync() {
    final sig = '${s.me['name']}|${s.me['about']}';
    if (sig != _meSig) {
      _meSig = sig;
      _name.text = '${s.me['name'] ?? ''}';
      _about.text = '${s.me['about'] ?? ''}';
    }
    if (mounted) setState(() {});
  }

  void _go(String t) {
    if (t == _tab) return;
    if (_tab == 'voice') {
      _micStop();
      _camStop();
    }
    setState(() => _tab = t);
    if (t == 'ai') _loadAi();
    if (t == 'voice') _loadDevices();
  }

  T _pref<T>(String k) => (_p?.get(k) ?? prefDefaults[k]) as T;
  Future<void> _setPref(String k, Object? v) async {
    final p = _p ?? await SharedPreferences.getInstance();
    if (v == null) {
      await p.remove(k);
    } else if (v is bool) {
      await p.setBool(k, v);
    } else if (v is int) {
      await p.setInt(k, v);
    } else {
      await p.setString(k, '$v');
    }
    // đang trong phòng thoại: mở lại micro với lọc ồn / vọng / cân bằng mới (web: switchMic)
    final v2 = Voice.current;
    if (v2 != null && v2.chId != null && const {'voice.ns', 'voice.ec', 'voice.agc', 'voice.ai'}.contains(k)) await v2.setMic(v2.pref('mic'));
    if (mounted) setState(() {});
  }

  Future<void> _run(Future<void> Function() f, [String? ok]) async {
    setState(() => _busy = true);
    await tryApi(context, f, ok);
    if (mounted) setState(() => _busy = false);
  }

  String get _deptName => '${s.departments.where((d) => d['id'] == s.me['deptId']).firstOrNull?['name'] ?? ''}';

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final me = s.me;
    return LayoutBuilder(
      builder: (context, c) {
        final pad = c.maxWidth >= 760 ? 24.0 : 14.0;
        final wide = c.maxWidth >= 1000;
        final dark = Theme.of(context).brightness == Brightness.dark;
        return AbsorbPointer(
          absorbing: _busy,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              Padding(
                padding: EdgeInsets.only(right: pad),
                child: Row(
                  children: [
                    Expanded(
                      child: HrHeader(
                        Icons.manage_accounts_outlined,
                        'Cài đặt người dùng',
                        [me['email'], positions[me['position']], _deptName].where((x) => x != null && '$x'.isNotEmpty).join(' · '),
                        pad: pad,
                      ),
                    ),
                    IconButton(
                      tooltip: dark ? 'Chuyển sang giao diện sáng' : 'Chuyển sang giao diện tối',
                      onPressed: () => s.toggleTheme(dark),
                      icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
                    ),
                    if (c.maxWidth >= 520)
                      OutlinedButton.icon(onPressed: s.logout, icon: const Icon(Icons.logout, size: 18), label: const Text('Đăng xuất'))
                    else
                      IconButton(tooltip: 'Đăng xuất', onPressed: s.logout, icon: const Icon(Icons.logout)),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              HrTabs(settingsTabs, _tab, _go, pad: pad),
              if (_busy) const LinearProgressIndicator(minHeight: 2) else const SizedBox(height: 2),
              Padding(
                padding: EdgeInsets.fromLTRB(pad, 14, pad, 0),
                child: switch (_tab) {
                  'profile' => _profile(n, wide),
                  'voice' => _voice(n, wide),
                  'look' => _look(n, wide),
                  'security' => _security(n, wide),
                  'ai' => _aiTab(n),
                  _ => _privacy(n),
                },
              ),
            ],
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------- Hồ sơ
  Future<void> _profilePost(Map<String, dynamic> body, [String? ok]) => _run(() async {
    await s.api.post('/api/me/profile', body);
    await s.loadBootstrap();
  }, ok);

  Future<void> _pick(String kind) => _run(() async {
    final url = await pickAndUploadImage(s, kind);
    if (url == null) return;
    await s.api.post('/api/me/profile', {kind == 'me-avatar' ? 'avatar' : 'banner': url});
    await s.loadBootstrap();
    if (mounted) adminToast(context, 'Đã cập nhật ảnh');
  });

  Widget _profile(Neo n, bool wide) {
    final me = s.me;
    final tint = hexColor(me['color'], n.acc);
    final banner = me['banner'] as String?;
    final card = ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: ColoredBox(
        color: n.card2,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 5 / 2,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  banner != null
                      ? Image.network(s.api.abs(banner), headers: s.api.authHeaders, fit: BoxFit.cover, errorBuilder: (_, _, _) => ColoredBox(color: tint))
                      : DecoratedBox(
                          decoration: BoxDecoration(gradient: LinearGradient(colors: [tint, Color.lerp(tint, const Color(0xFF0E1014), .6)!])),
                        ),
                  Positioned(
                    right: 8,
                    top: 8,
                    child: IconButton.filledTonal(tooltip: 'Đổi banner', onPressed: () => _pick('me-banner'), icon: const Icon(Icons.image_outlined, size: 18)),
                  ),
                ],
              ),
            ),
            Transform.translate(
              offset: const Offset(0, -34),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      button: true,
                      label: 'Đổi ảnh đại diện',
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => _pick('me-avatar'),
                        child: Container(
                          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: n.card2, width: 5)),
                          child: Avatar(s, User(me), size: 80),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text('${me['name'] ?? ''}', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (me['isAdmin'] == true) const HrChip('Quản trị', tone: 'warn'),
                        if (positions[me['position']] != null) HrChip(positions[me['position']]!),
                        if (_deptName.isNotEmpty) HrChip(_deptName),
                      ],
                    ),
                    if ('${me['about'] ?? ''}'.isNotEmpty) ...[const SizedBox(height: 8), Text('${me['about']}', style: TextStyle(color: n.mut))],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    final form = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(onPressed: () => _pick('me-avatar'), icon: const Icon(Icons.image_outlined, size: 18), label: const Text('Đổi ảnh đại diện')),
            if (me['avatar'] != null)
              IconButton.outlined(tooltip: 'Xoá ảnh đại diện', color: n.bad, onPressed: () => _profilePost({'avatar': null}), icon: const Icon(Icons.delete_outline, size: 18)),
            OutlinedButton.icon(onPressed: () => _pick('me-banner'), icon: const Icon(Icons.image_outlined, size: 18), label: Text(me['banner'] != null ? 'Đổi banner' : 'Thêm banner')),
            if (me['banner'] != null)
              IconButton.outlined(tooltip: 'Xoá banner', color: n.bad, onPressed: () => _profilePost({'banner': null}), icon: const Icon(Icons.delete_outline, size: 18)),
          ],
        ),
        const SizedBox(height: 8),
        Text('Ảnh đại diện cắt vuông 256×256, banner 960×384 (5:2). GIF động dưới 2 MB được giữ nguyên.', style: TextStyle(color: n.faint, fontSize: 13)),
        const SizedBox(height: 14),
        Text('Màu hồ sơ (dùng khi chưa có banner)', style: TextStyle(color: n.mut, fontSize: 13, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [for (final col in deptColors) Swatch(hexColor(col), on: me['color'] == col, label: 'Màu $col', onTap: () => _profilePost({'color': col}))],
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _name,
          maxLength: 80,
          decoration: const InputDecoration(labelText: 'Tên hiển thị', counterText: ''),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _about,
          maxLength: 190,
          minLines: 3,
          maxLines: 5,
          decoration: const InputDecoration(labelText: 'Giới thiệu ngắn', hintText: 'Ví dụ: Phụ trách dự án A · làm việc 8h–17h'),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            onPressed: () {
              if (_name.text.trim().isEmpty) return adminToast(context, 'Tên hiển thị không được để trống');
              _profilePost({'name': _name.text.trim(), 'about': _about.text.trim()}, 'Đã lưu hồ sơ');
            },
            child: const Text('Lưu hồ sơ'),
          ),
        ),
      ],
    );
    return AdminPanel(
      'Hồ sơ',
      note: 'Mọi người trong công ty thấy ảnh, tên và giới thiệu này.${s.companies.length > 1 ? ' Tài khoản dùng chung nên các công ty khác cũng thấy.' : ''}',
      children: [
        wide
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 340, child: card),
                  const SizedBox(width: 20),
                  Expanded(child: form),
                ],
              )
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [card, form]),
      ],
    );
  }

  // ---------------------------------------------------------------- Bảo mật
  Widget _security(Neo n, bool wide) {
    final on = s.me['totpEnabled'] == true;
    final codeField = SizedBox(
      width: 200,
      child: TextField(
        controller: _code,
        keyboardType: TextInputType.number,
        maxLength: 6,
        autofillHints: const [AutofillHints.oneTimeCode],
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(labelText: on ? 'Nhập mã hiện tại để tắt' : 'Mã 6 số', counterText: ''),
      ),
    );
    final tfa = AdminPanel(
      'Xác thực 2 lớp',
      icon: Icons.verified_user_outlined,
      children: [
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (on) const HrChip('Đang bật', tone: 'good'),
            Text(
              on ? 'Mỗi lần đăng nhập cần thêm mã 6 số từ điện thoại.' : 'Chưa bật. Nên bật để tài khoản an toàn hơn: dùng Google Authenticator, Microsoft Authenticator hoặc ứng dụng tương tự.',
              style: TextStyle(color: n.mut),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (on)
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              codeField,
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: n.bad),
                onPressed: () => _run(() async {
                  await s.api.post('/api/me/2fa/disable', {'code': _code.text.trim()});
                  _code.clear();
                  await s.loadBootstrap();
                }, 'Đã tắt xác thực 2 lớp'),
                child: const Text('Tắt xác thực 2 lớp'),
              ),
            ],
          )
        else if (_tfa == null)
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              onPressed: () => _run(() async {
                final r = await s.api.post('/api/me/2fa/start') as Map;
                setState(() => _tfa = r);
              }),
              child: const Text('Bật xác thực 2 lớp'),
            ),
          )
        else
          Wrap(
            spacing: 24,
            runSpacing: 16,
            children: [
              QrView('${_tfa!['otpauth']}', size: 200, label: 'Mã QR để thêm NeoBusiness vào ứng dụng xác thực'),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (i, t) in ['Mở ứng dụng xác thực trên điện thoại.', 'Quét mã QR bên cạnh. Không quét được thì nhập mã khoá bên dưới.', 'Nhập mã 6 số ứng dụng hiện ra để xác nhận.'].indexed)
                      Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('${i + 1}. $t', style: const TextStyle(height: 1.5))),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(8)),
                      child: SelectableText(
                        '${_tfa!['secret']}'.replaceAllMapped(RegExp(r'.{4}'), (m) => '${m[0]} ').trim(),
                        style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700, letterSpacing: 1),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        codeField,
                        FilledButton(
                          onPressed: () => _run(() async {
                            await s.api.post('/api/me/2fa/confirm', {'code': _code.text.trim()});
                            _code.clear();
                            _tfa = null;
                            await s.loadBootstrap();
                          }, 'Đã bật xác thực 2 lớp'),
                          child: const Text('Xác nhận và bật'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
      ],
    );
    final pw = AdminPanel(
      'Đổi mật khẩu',
      icon: Icons.password,
      children: [
        TextField(
          controller: _cur,
          obscureText: true,
          autofillHints: const [AutofillHints.password],
          decoration: const InputDecoration(labelText: 'Mật khẩu hiện tại'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _next,
          obscureText: true,
          autofillHints: const [AutofillHints.newPassword],
          decoration: const InputDecoration(labelText: 'Mật khẩu mới (ít nhất 8 ký tự)'),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            onPressed: () => _run(() async {
              await s.api.post('/api/me/password', {'current': _cur.text, 'next': _next.text});
              _cur.clear();
              _next.clear();
            }, 'Đã đổi mật khẩu. Các thiết bị khác đã bị đăng xuất.'),
            child: const Text('Đổi mật khẩu'),
          ),
        ),
      ],
    );
    return panelPair(wide, tfa, pw);
  }

  // ---------------------------------------------------------------- Neox trên Claude
  Future<void> _loadAi() async {
    try {
      final d = await s.api.get('/api/me/ai-grants') as Map;
      if (!mounted) return;
      setState(() {
        _ai = d;
        _aiErr = null;
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _aiErr = e.message);
    }
  }

  Widget _aiTab(Neo n) {
    if (_aiErr != null) return Text(_aiErr!, style: TextStyle(color: n.bad));
    final d = _ai;
    if (d == null) return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
    final lead = s.me['isAdmin'] == true || s.departments.any((x) => x['id'] == s.me['deptId'] && x['kind'] == 'leadership');
    final url = '${d['mcpUrl']}';
    final grants = ((d['grants'] ?? []) as List).cast<Map>();
    Widget step(int i, List<InlineSpan> t) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text.rich(TextSpan(children: [TextSpan(text: '$i. '), ...t]), style: const TextStyle(height: 1.5)),
    );
    const b = TextStyle(fontWeight: FontWeight.w700);
    return AdminPanel(
      'Dùng Neox từ Claude',
      icon: Icons.auto_awesome_outlined,
      note: 'Kết nối Claude với NeoBusiness để Claude nắm đầu việc, tóm tắt tình hình, giao và nhắc việc thay bạn.${lead ? '' : ' Chỉ Ban lãnh đạo hoặc quản trị viên kết nối được.'}',
      children: [
        step(1, const [
          TextSpan(text: 'Mở Claude (claude.ai hoặc app Claude) → '),
          TextSpan(text: 'Cài đặt → Connectors (Kết nối)', style: b),
          TextSpan(text: ' → '),
          TextSpan(text: 'Thêm connector tuỳ chỉnh', style: b),
          TextSpan(text: '.'),
        ]),
        step(2, const [
          TextSpan(text: 'Đặt tên '),
          TextSpan(text: 'NeoBusiness', style: b),
          TextSpan(text: ', dán địa chỉ:'),
        ]),
        Padding(
          padding: const EdgeInsets.only(left: 16, bottom: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(8)),
                child: SelectableText(url, style: const TextStyle(fontFamily: 'monospace')),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: url));
                  if (mounted) adminToast(context, 'Đã chép địa chỉ');
                },
                icon: const Icon(Icons.copy, size: 16),
                label: const Text('Chép'),
              ),
            ],
          ),
        ),
        step(3, const [
          TextSpan(text: 'Bấm Kết nối, đăng nhập NeoBusiness, chọn công ty rồi bấm '),
          TextSpan(text: 'Cho phép', style: b),
          TextSpan(text: '.'),
        ]),
        step(4, const [TextSpan(text: 'Trong cuộc trò chuyện, hỏi ví dụ: “Tóm tắt việc đang trễ hạn của công ty”.')]),
        const SizedBox(height: 8),
        Text('ĐANG KẾT NỐI', style: TextStyle(color: n.mut, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: .5)),
        const SizedBox(height: 6),
        if (grants.isEmpty) Text('Chưa có kết nối nào.', style: TextStyle(color: n.mut)),
        for (final g in grants)
          HrRow(
            leading: Icon(Icons.auto_awesome, size: 18, color: n.acct),
            title: '${g['client']}',
            sub: [
              '${g['company']}',
              'từ ${hrDate(g['createdAt'] as int)}',
              if (g['lastUsed'] != null) 'dùng lần cuối ${hrWhen(g['lastUsed'] as int)}',
            ].join(' · '),
            actions: [
              OutlinedButton(
                style: _sure.contains(g['id']) ? OutlinedButton.styleFrom(foregroundColor: n.bad) : null,
                onPressed: () async {
                  if (!_sure.contains(g['id'])) {
                    setState(() => _sure.add(g['id'] as Object));
                    return adminToast(context, 'Bấm lần nữa để ngắt kết nối');
                  }
                  if (await tryApi(context, () => s.api.post('/api/me/ai-grants/${g['id']}/revoke'), 'Đã ngắt kết nối')) _loadAi();
                },
                child: Text(_sure.contains(g['id']) ? 'Bấm lần nữa để ngắt' : 'Ngắt kết nối'),
              ),
            ],
          ),
      ],
    );
  }

  // ---------------------------------------------------------------- Quyền riêng tư
  Future<void> _export() => _run(() async {
    final d = await s.api.get('/api/me/export');
    final now = DateTime.now();
    final name = 'bexbusiness-du-lieu-cua-toi-${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}.json';
    final saved = await FilePicker.saveFile(fileName: name, bytes: utf8.encode(const JsonEncoder.withIndent('  ').convert(d)), mimeType: 'application/json');
    if (saved != null && mounted) adminToast(context, 'Đã lưu $name');
  });

  Widget _privacy(Neo n) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AdminPanel(
        'Dữ liệu của tôi',
        note: 'Tải về toàn bộ dữ liệu cá nhân của bạn (hồ sơ, tin nhắn, chấm công, đơn từ, công việc, điểm…) dưới dạng tệp JSON.',
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(onPressed: _export, icon: const Icon(Icons.download, size: 18), label: const Text('Tải dữ liệu của tôi')),
              OutlinedButton.icon(onPressed: () => showPrivacyPolicy(context), icon: const Icon(Icons.shield_outlined, size: 18), label: const Text('Đọc chính sách quyền riêng tư')),
            ],
          ),
        ],
      ),
      const SizedBox(height: 16),
      Material(
        color: n.bad.withValues(alpha: .06),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: n.bad.withValues(alpha: .5)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Xoá tài khoản', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text(
                  'Xoá vĩnh viễn tin nhắn riêng, tệp cá nhân, ảnh và thông tin hồ sơ. Hồ sơ công việc (chấm công, đơn từ, việc, hợp đồng, tin trong kênh) được công ty giữ lại và hiện tên "Người dùng đã xoá". Không khôi phục được.',
                  style: TextStyle(color: n.mut, fontSize: 13.5),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _delPw,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Mật khẩu hiện tại'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _delOk,
                  decoration: const InputDecoration(labelText: 'Gõ chữ XOÁ để xác nhận'),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: n.bad),
                    onPressed: () => _run(() async {
                      await s.api.post('/api/me/delete', {'password': _delPw.text, 'confirm': _delOk.text});
                      if (mounted) adminToast(context, 'Đã xoá tài khoản');
                      await s.logout();
                    }),
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: const Text('Xoá tài khoản của tôi'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ],
  );

  // ---------------------------------------------------------------- Giao diện và thông báo
  Widget _look(Neo n, bool wide) {
    final theme = s.theme;
    Widget pick(String k, String label, IconData ic) {
      final on = theme == k;
      return Semantics(
        selected: on,
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () async {
            if (k == 'system') {
              await s.api.setTheme('system');
              s.go(s.section); // báo cho app vẽ lại theo giao diện mới
            } else {
              await s.toggleTheme(k == 'light');
            }
          },
          child: Container(
            width: 132,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: on ? n.acc : n.line, width: on ? 2 : 1),
            ),
            child: Column(
              children: [
                Container(
                  height: 54,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    gradient: switch (k) {
                      'dark' => const LinearGradient(colors: [Color(0xFF0E1014), Color(0xFF20252F)]),
                      'light' => const LinearGradient(colors: [Color(0xFFF4F6F9), Color(0xFFE0E4EA)]),
                      _ => const LinearGradient(colors: [Color(0xFF0E1014), Color(0xFFF4F6F9)], stops: [.5, .5]),
                    },
                  ),
                  child: Center(child: Icon(ic, color: n.acc)),
                ),
                const SizedBox(height: 8),
                Text(label, style: TextStyle(fontWeight: on ? FontWeight.w800 : FontWeight.w500)),
              ],
            ),
          ),
        ),
      );
    }

    final mode = AdminPanel(
      'Chế độ màu',
      children: [
        Wrap(spacing: 10, runSpacing: 10, children: [pick('dark', 'Tối', Icons.dark_mode_outlined), pick('light', 'Sáng', Icons.light_mode_outlined), pick('system', 'Theo máy', Icons.brightness_auto_outlined)]),
      ],
    );
    final fs = AdminPanel(
      'Cỡ chữ tin nhắn',
      children: [
        DropdownButtonFormField<int>(
          initialValue: _pref<int>('fs'),
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Cỡ chữ'),
          items: [for (final (k, v) in const [(14, 'Nhỏ'), (15, 'Vừa'), (17, 'Lớn'), (19, 'Rất lớn')]) DropdownMenuItem(value: k, child: Text('$v (${k}px)'))],
          onChanged: (v) {
            _setPref('fs', v);
            if (v != null) msgFontSize.value = v.toDouble();
          },
        ),
      ],
    );
    final vol = _pref<int>('vol');
    final sound = AdminPanel(
      'Âm thanh hệ thống',
      children: [
        Wrap(
          spacing: 16,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 280,
              child: DropdownButtonFormField<String>(
                initialValue: sfxThemes.containsKey(_pref<String>('sfxTheme')) ? _pref<String>('sfxTheme') : 'bex',
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Bộ âm thanh'),
                items: [for (final e in sfxThemes.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                onChanged: (v) => _setPref('sfxTheme', v).then((_) => Sfx.play('done', force: true)),
              ),
            ),
            SizedBox(
              width: 280,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(TextSpan(children: [const TextSpan(text: 'Âm lượng: '), TextSpan(text: '$vol%', style: const TextStyle(fontWeight: FontWeight.w800))]), style: TextStyle(color: n.mut, fontSize: 13)),
                  Slider(
                    value: vol.toDouble(),
                    min: 0,
                    max: 100,
                    divisions: 20,
                    label: '$vol%',
                    onChanged: (v) => _setPref('vol', v.round()),
                    onChangeEnd: (_) => Sfx.play('done', force: true),
                  ),
                ],
              ),
            ),
          ],
        ),
        // nghe thử từng âm (sfx-grid của web)
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final e in Sfx.names.entries)
            OutlinedButton.icon(onPressed: () => Sfx.play(e.key, force: true), icon: const Icon(Icons.volume_up_outlined, size: 16), label: Text(e.value)),
        ]),
        swRow(context, 'Âm báo tin nhắn mới', 'Khi có tin ở kênh hoặc cuộc trò chuyện bạn không mở', _pref<bool>('sound'), (v) => _setPref('sound', v)),
        swRow(context, 'Thông báo trên màn hình', 'Báo tin nhắn riêng, ai đó nhắc tên bạn, việc được giao, kết quả duyệt.', _pref<bool>('notify'), (v) => _setPref('notify', v)),
        if (_pref<bool>('notify'))
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              onPressed: () => s.notifier.show('NeoBusiness', 'Thông báo thử: bạn sẽ nhận được thông báo như thế này.', 'home'),
              icon: const Icon(Icons.notifications_none, size: 16),
              label: const Text('Gửi thông báo thử'),
            ),
          ),
      ],
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [panelPair(wide, mode, fs), const SizedBox(height: 16), sound]);
  }

  // ---------------------------------------------------------------- Giọng nói và video
  Future<void> _loadDevices() async {
    try {
      final l = await navigator.mediaDevices.enumerateDevices();
      if (mounted) setState(() => _devs = l);
    } catch (_) {} // máy không có WebRTC (bản thử trên Linux, kiểm thử): để danh sách trống
  }

  Map<String, dynamic> get _audioC => {
    'echoCancellation': _pref<bool>('voice.ec'),
    'noiseSuppression': _pref<bool>('voice.ai') || _pref<bool>('voice.ns'),
    'autoGainControl': _pref<bool>('voice.agc'),
    if (_p?.getString('voice.mic') != null) 'deviceId': _p!.getString('voice.mic'),
  };

  Future<void> _micStart() async {
    try {
      final st = await navigator.mediaDevices.getUserMedia({'audio': _audioC, 'video': false});
      _mic = st;
      final a = await createPeerConnection({}), b = await createPeerConnection({});
      _la = a;
      _lb = b;
      a.onIceCandidate = (c) => b.addCandidate(c);
      b.onIceCandidate = (c) => a.addCandidate(c);
      b.onTrack = (e) {
        _echo = e.track;
        e.track.enabled = _monitor;
      };
      await a.addTrack(st.getAudioTracks().first, st);
      final o = await a.createOffer();
      await a.setLocalDescription(o);
      await b.setRemoteDescription(o);
      final ans = await b.createAnswer();
      await b.setLocalDescription(ans);
      await a.setRemoteDescription(ans);
      _meterT = Timer.periodic(const Duration(milliseconds: 150), (_) async {
        double lv = 0;
        for (final r in await a.getStats()) {
          final v = r.values['audioLevel'];
          if ((r.type == 'media-source' || r.type == 'track') && v is num) lv = v.toDouble();
        }
        if (mounted) setState(() => _level = lv);
      });
      if (mounted) setState(() {});
    } catch (e) {
      await _micStop();
      if (mounted) adminToast(context, 'Không mở được micro: $e', 7000);
    }
  }

  Future<void> _micStop() async {
    _meterT?.cancel();
    _meterT = null;
    final m = _mic, a = _la, b = _lb;
    _mic = null;
    _la = _lb = null;
    _echo = null;
    _level = 0;
    _monitor = false;
    for (final t in m?.getTracks() ?? <MediaStreamTrack>[]) {
      await t.stop();
    }
    await m?.dispose();
    await a?.close();
    await b?.close();
  }

  Future<void> _camStart() async {
    try {
      final r = RTCVideoRenderer();
      await r.initialize();
      final st = await navigator.mediaDevices.getUserMedia({
        'audio': false,
        'video': {
          'width': 640,
          'height': 360,
          if (_p?.getString('voice.cam') != null) 'deviceId': _p!.getString('voice.cam'),
        },
      });
      r.srcObject = st;
      if (!mounted) {
        for (final t in st.getTracks()) {
          await t.stop();
        }
        await r.dispose();
        return;
      }
      setState(() {
        _camR = r;
        _camS = st;
      });
    } catch (e) {
      if (mounted) adminToast(context, 'Không mở được camera: $e', 7000);
    }
  }

  Future<void> _camStop() async {
    final st = _camS, r = _camR;
    _camS = null;
    _camR = null;
    for (final t in st?.getTracks() ?? <MediaStreamTrack>[]) {
      await t.stop();
    }
    await st?.dispose();
    r?.srcObject = null;
    await r?.dispose();
  }

  Widget _devPick(String kind, String key, String label, {Future<void> Function()? after}) {
    final opts = _devs.where((d) => d.kind == kind && d.deviceId.isNotEmpty && d.deviceId != 'default').toList();
    final cur = _p?.getString(key);
    return DropdownButtonFormField<String?>(
      key: ValueKey('$key|$cur|${opts.length}'),
      initialValue: opts.any((d) => d.deviceId == cur) ? cur : null,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        const DropdownMenuItem(value: null, child: Text('Mặc định của hệ thống')),
        for (final (i, d) in opts.indexed)
          DropdownMenuItem(
            value: d.deviceId,
            child: Text(d.label.isNotEmpty ? d.label : '${kind == 'audioinput' ? 'Micro' : kind == 'videoinput' ? 'Camera' : 'Loa'} ${i + 1}', overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) async {
        await _setPref(key, v);
        await after?.call();
      },
    );
  }

  Widget _vpanel(IconData i, String title, List<Widget> children) => AdminPanel(title, icon: i, children: children);

  Widget _voice(Neo n, bool wide) {
    final testing = _mic != null;
    final mic = _vpanel(Icons.mic_none, 'Micro', [
      _devPick('audioinput', 'voice.mic', 'Thiết bị đầu vào', after: () async {
        if (_mic == null) return;
        await _micStop();
        await _micStart();
      }),
      const SizedBox(height: 14),
      Semantics(
        label: 'Mức âm micro',
        value: '${(_level * 100).round()}%',
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(value: _level.clamp(0, 1), minHeight: 10, color: _level > .05 ? n.good : n.faint, backgroundColor: n.card2),
        ),
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton(
            onPressed: () async {
              testing ? await _micStop() : await _micStart();
              if (mounted) setState(() {});
            },
            child: Text(testing ? 'Dừng thử' : 'Thử micro'),
          ),
          OutlinedButton.icon(
            onPressed: testing
                ? () => setState(() {
                    _monitor = !_monitor;
                    _echo?.enabled = _monitor;
                  })
                : null,
            icon: const Icon(Icons.headphones_outlined, size: 16),
            label: Text(_monitor ? 'Thôi nghe lại' : 'Nghe lại giọng mình'),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Text('Nói thử: thanh chuyển xanh là mọi người nghe được bạn. Đeo tai nghe khi nghe lại giọng mình.', style: TextStyle(color: n.faint, fontSize: 12)),
    ]);
    final spk = _vpanel(Icons.headphones_outlined, 'Loa / tai nghe', [
      _devPick('audiooutput', 'voice.spk', 'Thiết bị đầu ra', after: () async {
        final id = _p?.getString('voice.spk');
        if (id != null) await Helper.selectAudioOutput(id).catchError((_) {});
      }),
      const SizedBox(height: 6),
      swRow(context, 'Âm báo vào / rời phòng', 'Tiếng chuông khi có người vào hoặc rời', _pref<bool>('voice.joinTone'), (v) => _setPref('voice.joinTone', v)),
    ]);
    final ai = _vpanel(Icons.graphic_eq, 'Lọc ồn AI', [
      Text(
        'Lọc tiếng quạt, điều hoà, bàn phím, ồn văn phòng nhưng giữ giọng nói. Bản web dùng mạng nơ-ron RNNoise; app dùng bộ lọc ồn mạnh của WebRTC.',
        style: TextStyle(color: n.mut),
      ),
      swRow(context, 'Bật lọc ồn AI', 'Khi bật, khử tiếng ồn cơ bản tự tắt để không lọc hai lần', _pref<bool>('voice.ai'), (v) => _setPref('voice.ai', v)),
    ]);
    final camR = _camR;
    final mirror = _pref<bool>('voice.mirror');
    final cam = _vpanel(Icons.videocam_outlined, 'Camera', [
      Wrap(
        spacing: 16,
        runSpacing: 12,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 320,
              height: 180,
              color: n.card2,
              child: camR != null
                  ? RTCVideoView(camR, mirror: mirror, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)
                  : Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.videocam_off_outlined, size: 28, color: n.faint),
                        const SizedBox(height: 4),
                        Text('Camera đang tắt', style: TextStyle(color: n.faint, fontSize: 12)),
                      ],
                    ),
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _devPick('videoinput', 'voice.cam', 'Thiết bị camera', after: () async {
                  if (_camR == null) return;
                  await _camStop();
                  await _camStart();
                }),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    onPressed: () async {
                      camR != null ? await _camStop() : await _camStart();
                      if (mounted) setState(() {});
                    },
                    icon: Icon(camR != null ? Icons.videocam_off_outlined : Icons.videocam_outlined, size: 16),
                    label: Text(camR != null ? 'Tắt xem trước' : 'Bật xem trước'),
                  ),
                ),
                swRow(context, 'Lật ảnh của tôi như soi gương', 'Chỉ bạn thấy bị lật; người khác vẫn thấy đúng chiều', mirror, (v) => _setPref('voice.mirror', v)),
                Text('Bật camera trong phòng thoại bằng nút camera. Camera gửi ở 640×360 để tiết kiệm mạng.', style: TextStyle(color: n.faint, fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    ]);
    final proc = _vpanel(Icons.tune, 'Xử lý giọng nói', [
      if (!_pref<bool>('voice.ai')) swRow(context, 'Khử tiếng ồn cơ bản', 'Lọc ồn cơ bản, dùng khi tắt lọc ồn AI', _pref<bool>('voice.ns'), (v) => _setPref('voice.ns', v)),
      swRow(context, 'Khử tiếng vọng', 'Nên bật khi dùng loa ngoài thay vì tai nghe', _pref<bool>('voice.ec'), (v) => _setPref('voice.ec', v)),
      swRow(context, 'Tự cân bằng âm lượng', 'Tự chỉnh to nhỏ khi bạn nói gần hoặc xa micro', _pref<bool>('voice.agc'), (v) => _setPref('voice.agc', v)),
    ]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        panelPair(wide, mic, spk),
        const SizedBox(height: 16),
        ai,
        const SizedBox(height: 16),
        cam,
        const SizedBox(height: 16),
        proc,
        const SizedBox(height: 12),
        Text(
          'Âm thanh và hình đi thẳng giữa các máy, tối đa ${s.boot['voiceMax'] ?? 25} người một phòng. Thiết bị chọn ở đây được dùng ở lần vào phòng thoại tiếp theo.',
          style: TextStyle(color: n.faint, fontSize: 12),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Chính sách quyền riêng tư (PRIVACY_HTML của web)

const _privacy = [
  ('', 'Bản mẫu do NeoBusiness cung cấp. Công ty vận hành nền tảng nên rà soát cùng luật sư trước khi công bố chính thức.'),
  (
    '1. Dữ liệu chúng tôi lưu',
    '• Thông tin tài khoản: họ tên, email, ảnh đại diện, chức vụ, phòng ban do công ty bạn cấp.\n• Nội dung bạn tạo: tin nhắn, tệp, lịch, công việc, đơn từ, hợp đồng.\n• Chấm công: giờ vào / ra, cách chấm (WiFi, mã QR, ứng dụng) và địa chỉ IP lúc chấm.\n• Nhật ký đăng nhập và thao tác quản trị để bảo mật.\nÂm thanh và hình ảnh cuộc gọi đi thẳng giữa các máy (WebRTC), máy chủ không ghi lại.',
  ),
  (
    '2. Ai xem được',
    '• Tin nhắn riêng: chỉ hai người trong cuộc. Quản trị viên không đọc được.\n• Kênh phòng ban: thành viên phòng và Ban lãnh đạo. Nhóm riêng tư: chỉ thành viên nhóm; truy cập khẩn cấp bắt buộc ghi lý do, có thời hạn và báo cho cả nhóm.\n• Chấm công, đơn từ: bạn, người duyệt, Nhân sự, Ban lãnh đạo của công ty.',
  ),
  ('3. Lưu ở đâu', 'Trên máy chủ do công ty vận hành nền tảng quản lý. Không bán hay chia sẻ cho bên thứ ba quảng cáo.'),
  (
    '4. Quyền của bạn',
    '• Xem và tải về dữ liệu cá nhân: Cài đặt người dùng > Quyền riêng tư > Tải dữ liệu của tôi.\n• Sửa hồ sơ trong Cài đặt người dùng.\n• Xoá tài khoản: tin nhắn riêng, tệp cá nhân, ảnh và thông tin hồ sơ bị xoá. Hồ sơ công việc (chấm công, đơn từ, việc được giao, hợp đồng, tin trong kênh công ty) được công ty giữ lại theo nghĩa vụ lao động, kế toán, và hiển thị là "Người dùng đã xoá".\n• Phản đối, hạn chế xử lý: liên hệ quản trị viên công ty hoặc nhà vận hành nền tảng.\nChính sách tham chiếu Nghị định 13/2023/NĐ-CP về bảo vệ dữ liệu cá nhân.',
  ),
];

Future<void> showPrivacyPolicy(BuildContext context) => showDialog(
  context: context,
  builder: (c) => AlertDialog(
    title: const Text('Chính sách quyền riêng tư'),
    content: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (h, t) in _privacy) ...[
              if (h.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 12, bottom: 4), child: Text(h, style: const TextStyle(fontWeight: FontWeight.w800))),
              Text(t, style: TextStyle(height: 1.5, color: h.isEmpty ? c.neo.mut : null)),
            ],
          ],
        ),
      ),
    ),
    actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Đóng'))],
  ),
);
