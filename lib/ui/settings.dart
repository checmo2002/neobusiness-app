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
import 'company_settings.dart' show adminToast, deptColors, hexColor, pickAndUploadImage;
import 'daily_kit.dart' show TopBar, Btn, BtnKind, WPanel, WChip, Fl, flInput, flText, pagePad;
import 'icons.dart';
import 'jobs.dart' show hrDate, hrWhen;
import 'login.dart' show webField;
import 'personal.dart' show showPrivacy;

// ---------------------------------------------------------------- dùng chung với plan.dart / platform.dart

/// Mã QR vẽ bằng Dart thuần (gói qr): nền trắng, viền trắng 2 ô như web.
class QrView extends StatelessWidget {
  const QrView(this.data, {super.key, this.size = 200, this.label, this.pad = 8, this.radius = 10});
  final String data;
  final double size, pad, radius;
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
        padding: EdgeInsets.all(pad),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(radius)),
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
    final cell = size.shortestSide / (n + 4); // lề 2 ô như createSvgTag({margin: 2}) của web
    final p = Paint()..color = Colors.black;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (img.isDark(y, x)) canvas.drawRect(Rect.fromLTWH((x + 2) * cell, (y + 2) * cell, cell + .3, cell + .3), p);
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.img != img;
}

/// .switch của web: 44×26, nền --neut (bật: --good), nút tròn trắng 20.
class WebSwitch extends StatelessWidget {
  const WebSwitch(this.value, this.onChanged, {super.key});
  final bool value;
  final ValueChanged<bool>? onChanged;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Semantics(
      toggled: value,
      child: GestureDetector(
        onTap: onChanged == null ? null : () => onChanged!(!value),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 44,
            height: 26,
            padding: const EdgeInsets.all(3),
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            decoration: BoxDecoration(color: value ? n.good : n.neut, borderRadius: BorderRadius.circular(13)),
            child: Container(
              width: 20,
              height: 20,
              decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
            ),
          ),
        ),
      ),
    );
  }
}

/// Dòng bật / tắt như .sw-row của web: tiêu đề 15/700, ghi chú 13 --mut, công tắc bên phải, gạch dưới (trừ dòng cuối: [line] false).
Widget swRow(BuildContext context, String title, String? note, bool value, ValueChanged<bool> onChanged, {bool line = true, double pad = 12}) => MouseRegion(
  cursor: SystemMouseCursors.click,
  child: GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: () => onChanged(!value),
    child: Container(
      padding: EdgeInsets.symmetric(vertical: pad),
      decoration: BoxDecoration(
        border: line ? Border(bottom: BorderSide(color: context.neo.line)) : null,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                if (note != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(note, style: TextStyle(color: context.neo.mut, fontSize: 13)),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          WebSwitch(value, onChanged),
        ],
      ),
    ),
  ),
);

/// Hai khung cạnh nhau (.cols khi vùng trang rộng ≥ 1200), chồng lên nhau khi hẹp; cách 18.
Widget panelPair(bool wide, Widget a, Widget b) => wide
    ? Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: a),
          const SizedBox(width: 18),
          Expanded(child: b),
        ],
      ) // shortcut: lưới web kéo hai khung cao bằng nhau; IntrinsicHeight không dùng được với LayoutBuilder bên trong
    : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, const SizedBox(height: 18), b]);

/// Ô nhập .input của web (cao 44, chữ 16).
Widget webInput(
  TextEditingController c, {
  bool pw = false,
  String? hint,
  TextInputType? type,
  int lines = 1,
  int? max,
  Iterable<String>? hints,
  List<TextInputFormatter>? fmt,
  ValueChanged<String>? submit,
}) => TextField(
  controller: c,
  obscureText: pw,
  keyboardType: type,
  minLines: lines,
  maxLines: lines,
  maxLength: max,
  autofillHints: hints,
  inputFormatters: fmt,
  onSubmitted: submit,
  style: const TextStyle(fontSize: 16),
  decoration: InputDecoration(hintText: hint, counterText: '', contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10)),
);

/// select.input của web.
Widget webSelect<T>(BuildContext context, T value, List<(T, String)> items, ValueChanged<T?> onChanged, {Key? key}) {
  final n = context.neo;
  return DropdownButtonFormField<T>(
    key: key,
    initialValue: items.any((i) => i.$1 == value) ? value : null,
    isExpanded: true,
    dropdownColor: n.card,
    icon: NeoIcon('chevD', size: 16, color: n.tx),
    style: TextStyle(fontSize: 16, color: n.tx, fontFamily: 'BeVietnamPro'),
    decoration: const InputDecoration(contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 9)),
    items: [
      for (final i in items)
        DropdownMenuItem(
          value: i.$1,
          child: Text(i.$2, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: onChanged,
  );
}

/// form.row của web: các .field chia đều một hàng (mỗi ô tối thiểu 180), nút cuối hàng cao 44 canh đáy; hẹp thì xuống dòng.
Widget webFormRow(List<Widget> fields, Widget? button) => LayoutBuilder(
  builder: (context, c) {
    final need = fields.length * 192 + (button == null ? 0 : 160);
    if (c.maxWidth < need) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...fields,
          if (button != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Align(alignment: Alignment.centerLeft, child: button),
            ),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final (i, f) in fields.indexed) ...[if (i > 0) const SizedBox(width: 12), Expanded(child: f)],
        if (button != null) ...[const SizedBox(width: 12), button],
      ],
    );
  },
);

/// .tabs / .tab của web: thẻ cao 36 bo 9, đang chọn nền đỏ 16% chữ --acct; gạch dưới cả hàng.
class WebTabs extends StatelessWidget {
  const WebTabs(this.items, this.value, this.onChanged, {super.key});
  final List<(String, String)> items;
  final String value;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.only(bottom: 10),
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.neo.line)),
    ),
    child: Wrap(spacing: 6, runSpacing: 6, children: [for (final t in items) _WebTab(t.$2, t.$1 == value, () => onChanged(t.$1))]),
  );
}

class _WebTab extends StatefulWidget {
  const _WebTab(this.label, this.on, this.onTap);
  final String label;
  final bool on;
  final VoidCallback onTap;
  @override
  State<_WebTab> createState() => _WebTabState();
}

class _WebTabState extends State<_WebTab> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final on = widget.on;
    return Semantics(
      button: true,
      selected: on,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: on
                  ? n.acc.withValues(alpha: .16)
                  : _hover
                  ? n.card2
                  : null,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Center(
              widthFactor: 1,
              child: Text(
                widget.label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: on
                      ? n.acct
                      : _hover
                      ? n.tx
                      : n.mut,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// .hic: ô biểu tượng 32 bo 10, màu riêng, nền cùng màu 16%.
Widget hic(String icon, Color c) => Container(
  width: 32,
  height: 32,
  alignment: Alignment.center,
  decoration: BoxDecoration(color: c.withValues(alpha: .16), borderRadius: BorderRadius.circular(10)),
  child: NeoIcon(icon, size: 18, color: c),
);

/// Đệm vùng trang: .page (24; điện thoại 14 12 30), cộng thêm đệm .pmain .page-inner (24 clamp(14px,3vw,28px) 40)
/// khi trang nằm trong khung tài khoản cá nhân (.pshell, chưa thuộc công ty).
EdgeInsets pageInsets(BuildContext context, Store s) {
  final p = pagePad(context);
  if (s.phase != Phase.noCompany) return p;
  final x = (MediaQuery.sizeOf(context).width * .03).clamp(14.0, 28.0);
  return p + EdgeInsets.fromLTRB(x, 24, x, 40);
}

/// .sub-h: 11/800 chữ hoa --faint.
Widget subH(BuildContext context, String t, {double top = 12}) => Padding(
  padding: EdgeInsets.only(top: top, bottom: 6),
  child: Text(
    t.toUpperCase(),
    style: TextStyle(color: context.neo.faint, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: .66),
  ),
);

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
  ('profile', 'Hồ sơ', 'user'),
  ('voice', 'Giọng nói và video', 'mic'),
  ('look', 'Giao diện và thông báo', 'palette'),
  ('security', 'Bảo mật', 'shield'),
  ('ai', 'Neox trên Claude', 'sparkle'),
  ('privacy', 'Quyền riêng tư', 'lock'),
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
    return Column(
      children: [
        // header.top: tiêu đề, email · chức vụ · phòng, nút Đăng xuất, nút sáng/tối
        TopBar(
          s,
          'Cài đặt người dùng',
          sub: [me['email'], positions[me['position']], _deptName].where((x) => x != null && '$x'.isNotEmpty).join(' · '),
          actions: [Btn('Đăng xuất', icon: 'logout', onTap: s.logout)],
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, c) {
              final pad = pageInsets(context, s);
              // .cols: hai cột khi vùng .page (trừ đệm) rộng từ 1200
              final wide = c.maxWidth - pad.horizontal >= 1200;
              return AbsorbPointer(
                absorbing: _busy,
                child: SingleChildScrollView(
                  padding: pad,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1760),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          WebTabs([for (final t in settingsTabs) (t.$1, t.$2)], _tab, _go),
                          const SizedBox(height: 18),
                          switch (_tab) {
                            'profile' => _profile(n, c.maxWidth),
                            'voice' => _voice(n, c.maxWidth - pad.horizontal > 980),
                            'look' => _look(n, wide),
                            'security' => _security(n, wide),
                            'ai' => _aiTab(n),
                            _ => _privacy(n, wide),
                          },
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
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

  Widget _profile(Neo n, double w) {
    final me = s.me;
    final tint = hexColor(me['color'], avColors[((me['id'] ?? 0) as int) % avColors.length]);
    final banner = me['banner'] as String?;
    final dept = s.departments.where((d) => d['id'] == me['deptId']).firstOrNull;
    final role = roleStyles[me['position']];
    final rc = role?.$3 ?? n.mut;
    Widget chip(Widget lead, String t, {Color? c}) => Container(
      height: 26,
      padding: const EdgeInsets.fromLTRB(5, 0, 10, 0),
      decoration: BoxDecoration(
        color: c != null ? c.withValues(alpha: .14) : n.card2,
        borderRadius: BorderRadius.circular(13),
        border: c != null ? Border.all(color: c.withValues(alpha: .3)) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          lead,
          const SizedBox(width: 6),
          Text(
            t,
            style: TextStyle(fontSize: 12, fontWeight: c != null ? FontWeight.w700 : FontWeight.w600, color: c ?? n.mut),
          ),
        ],
      ),
    );
    Widget round(double d, Color bg, String icon, double size, VoidCallback onTap, String tip) => Tooltip(
      message: tip,
      child: GestureDetector(
        onTap: onTap,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Container(
            width: d,
            height: d,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
            child: NeoIcon(icon, size: size, color: Colors.white),
          ),
        ),
      ),
    );
    // .prof-card.big: rộng 300, nền --card2, banner 120, ảnh đại diện 88 có viền 5
    final card = Container(
      width: 300,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(14)),
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height: 120,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    banner != null
                        ? Image.network(
                            s.api.abs(banner),
                            headers: s.api.authHeaders,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => ColoredBox(color: tint),
                          )
                        : DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [tint, Neo.mix(tint, .4, const Color(0xFF0E1014))]),
                            ),
                          ),
                    Positioned(right: 8, top: 8, child: round(30, Colors.black.withValues(alpha: .55), 'image', 16, () => _pick('me-banner'), 'Đổi banner')),
                  ],
                ),
              ),
              Padding(
                // ảnh đại diện 88 nằm hẳn trên mép banner (web: .pc-av -46 cộng .av -42): chỉ còn gap 4 + 6 trên tên
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text('${me['name'] ?? ''}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                        ),
                        const SizedBox(width: 6),
                        RoleIcon(me['position'] as String?, size: 18),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        chip(RoleIcon(me['position'] as String?, size: 16), positions[me['position']] ?? 'Thành viên', c: rc),
                        if (dept != null) chip(Dav(s, dept, size: 16, radius: 5), '${dept['name']}'),
                      ],
                    ),
                    if ('${me['about'] ?? ''}'.isNotEmpty) ...[const SizedBox(height: 8), Text('${me['about']}', style: const TextStyle(fontSize: 13, height: 1.5))],
                  ],
                ),
              ),
            ],
          ),
          Positioned(
            left: 11,
            top: 27,
            child: Semantics(
              button: true,
              label: 'Đổi ảnh đại diện',
              child: GestureDetector(
                onTap: () => _pick('me-avatar'),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: n.card2, width: 5),
                      ),
                      child: Avatar(s, User(me), size: 88, online: s.online.contains(me['id']), dotBorder: n.card2),
                    ),
                    Positioned(right: 1, bottom: 1, child: round(28, n.acc, 'image', 15, () => _pick('me-avatar'), 'Đổi ảnh đại diện')),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
    final form = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            Btn('Đổi ảnh đại diện', icon: 'image', iconSize: 18, onTap: () => _pick('me-avatar')),
            if (me['avatar'] != null) Btn(null, icon: 'trash', iconSize: 18, square: true, kind: BtnKind.danger, tip: 'Xoá ảnh đại diện', onTap: () => _profilePost({'avatar': null})),
            Btn(me['banner'] != null ? 'Đổi banner' : 'Thêm banner', icon: 'image', iconSize: 18, onTap: () => _pick('me-banner')),
            if (me['banner'] != null) Btn(null, icon: 'trash', iconSize: 18, square: true, kind: BtnKind.danger, tip: 'Xoá banner', onTap: () => _profilePost({'banner': null})),
          ],
        ),
        const SizedBox(height: 8),
        Text('Ảnh đại diện cắt vuông 256×256, banner 960×384 (5:2). GIF động dưới 2 MB được giữ nguyên.', style: TextStyle(color: n.faint, fontSize: 13)),
        webField(
          context,
          'Màu hồ sơ (dùng khi chưa có banner)',
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final col in deptColors)
                GestureDetector(
                  onTap: () => _profilePost({'color': col}),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: hexColor(col),
                        border: Border.all(color: Colors.black.withValues(alpha: .15)),
                        boxShadow: me['color'] == col ? [BoxShadow(color: n.card, spreadRadius: 2), BoxShadow(color: n.tx, spreadRadius: 4)] : null,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        webField(context, 'Tên hiển thị', webInput(_name, max: 80)),
        webField(context, 'Giới thiệu ngắn', webInput(_about, max: 190, lines: 3, hint: 'Ví dụ: Phụ trách dự án A · làm việc 8h–17h')),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: Btn.primary(
            'Lưu hồ sơ',
            onTap: () {
              if (_name.text.trim().isEmpty) return adminToast(context, 'Tên hiển thị không được để trống');
              _profilePost({'name': _name.text.trim(), 'about': _about.text.trim()}, 'Đã lưu hồ sơ');
            },
          ),
        ),
      ],
    );
    return WPanel(
      title: 'Hồ sơ',
      titleGap: 4,
      children: [
        Text('Mọi người trong công ty thấy ảnh, tên và giới thiệu này.${s.companies.length > 1 ? ' Tài khoản dùng chung nên các công ty khác cũng thấy.' : ''}', style: TextStyle(color: n.mut)),
        const SizedBox(height: 16),
        // .prof: thẻ 300 + cột form (tối thiểu 300), cách 24; hẹp thì xuống dòng
        LayoutBuilder(
          builder: (context, c) => c.maxWidth >= 300 + 24 + 300
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    card,
                    const SizedBox(width: 24),
                    Expanded(child: form),
                  ],
                )
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [card, const SizedBox(height: 24), form]),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- Bảo mật
  Widget _security(Neo n, bool wide) {
    final on = s.me['totpEnabled'] == true;
    final code = webField(
      context,
      on ? 'Nhập mã hiện tại để tắt' : 'Mã 6 số',
      webInput(_code, type: TextInputType.number, max: 6, hints: const [AutofillHints.oneTimeCode], fmt: [FilteringTextInputFormatter.digitsOnly]),
    );
    final Widget body;
    if (on) {
      body = webFormRow(
        [code],
        Btn(
          'Tắt xác thực 2 lớp',
          kind: BtnKind.danger,
          height: 44,
          onTap: () => _run(() async {
            await s.api.post('/api/me/2fa/disable', {'code': _code.text.trim()});
            _code.clear();
            await s.loadBootstrap();
          }, 'Đã tắt xác thực 2 lớp'),
        ),
      );
    } else if (_tfa == null) {
      body = Align(
        alignment: Alignment.centerLeft,
        child: Btn.primary(
          'Bật xác thực 2 lớp',
          onTap: () => _run(() async {
            final r = await s.api.post('/api/me/2fa/start') as Map;
            setState(() => _tfa = r);
          }),
        ),
      );
    } else {
      final steps = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, t) in ['Mở ứng dụng xác thực trên điện thoại.', 'Quét mã QR bên cạnh. Không quét được thì nhập mã khoá bên dưới.', 'Nhập mã 6 số ứng dụng hiện ra để xác nhận.'].indexed)
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text('${i + 1}.  $t', style: const TextStyle(height: 1.7)),
            ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(8)),
            child: SelectableText(
              '${_tfa!['secret']}'.replaceAllMapped(RegExp(r'.{4}'), (m) => '${m[0]} ').trim(),
              style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w700, letterSpacing: 1),
            ),
          ),
          webFormRow(
            [code],
            Btn.primary(
              'Xác nhận và bật',
              height: 44,
              onTap: () => _run(() async {
                await s.api.post('/api/me/2fa/confirm', {'code': _code.text.trim()});
                _code.clear();
                _tfa = null;
                await s.loadBootstrap();
              }, 'Đã bật xác thực 2 lớp'),
            ),
          ),
        ],
      );
      // .qr-real: nền trắng đệm 10 bo 12, mã 180
      final qr = QrView('${_tfa!['otpauth']}', size: 200, pad: 10, radius: 12, label: 'Mã QR để thêm NeoBusiness vào ứng dụng xác thực');
      body = LayoutBuilder(
        builder: (context, c) => c.maxWidth >= 200 + 24 + 280
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  qr,
                  const SizedBox(width: 24),
                  Expanded(child: steps),
                ],
              )
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [qr, const SizedBox(height: 16), steps]),
      );
    }
    final tfa = WPanel(
      title: 'Xác thực 2 lớp',
      titleGap: 4,
      children: [
        Text.rich(
          TextSpan(
            children: [
              if (on)
                const WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: EdgeInsets.only(right: 4),
                    child: WChip('Đang bật', tone: 'good'),
                  ),
                ),
              TextSpan(
                text: on
                    ? 'Mỗi lần đăng nhập cần thêm mã 6 số từ điện thoại.'
                    : 'Chưa bật. Nên bật để tài khoản an toàn hơn: dùng Google Authenticator, Microsoft Authenticator hoặc ứng dụng tương tự.',
              ),
            ],
          ),
          style: TextStyle(color: n.mut),
        ),
        const SizedBox(height: 10),
        body,
      ],
    );
    final pw = WPanel(
      title: 'Đổi mật khẩu',
      titleGap: 4,
      children: [
        webFormRow(
          [
            webField(context, 'Mật khẩu hiện tại', webInput(_cur, pw: true, hints: const [AutofillHints.password])),
            webField(context, 'Mật khẩu mới (ít nhất 8 ký tự)', webInput(_next, pw: true, hints: const [AutofillHints.newPassword])),
          ],
          Btn(
            'Đổi mật khẩu',
            height: 44,
            onTap: () => _run(() async {
              await s.api.post('/api/me/password', {'current': _cur.text, 'next': _next.text});
              _cur.clear();
              _next.clear();
            }, 'Đã đổi mật khẩu. Các thiết bị khác đã bị đăng xuất.'),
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
    if (_aiErr != null) return Text(_aiErr!, style: TextStyle(color: n.bad, fontSize: 14, fontWeight: FontWeight.w600));
    final d = _ai;
    if (d == null) return Text('Đang tải…', style: TextStyle(color: n.mut));
    final lead = s.me['isAdmin'] == true || s.departments.any((x) => x['id'] == s.me['deptId'] && x['kind'] == 'leadership');
    final url = '${d['mcpUrl']}';
    final grants = ((d['grants'] ?? []) as List).cast<Map>();
    const b = TextStyle(fontWeight: FontWeight.w700);
    // ol.ai-steps
    Widget step(int i, List<InlineSpan> t) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 22, child: Text('$i.', style: const TextStyle(height: 1.6))),
          Expanded(
            child: Text.rich(TextSpan(children: t), style: const TextStyle(height: 1.6)),
          ),
        ],
      ),
    );
    return WPanel(
      title: 'Dùng Neox từ Claude',
      icon: 'sparkle',
      titleGap: 4,
      children: [
        Text.rich(
          TextSpan(
            children: [
              const TextSpan(text: 'Kết nối Claude với NeoBusiness để Claude nắm đầu việc, tóm tắt tình hình, giao và nhắc việc thay bạn. '),
              if (!lead) const TextSpan(text: 'Chỉ Ban lãnh đạo hoặc quản trị viên kết nối được.', style: b),
            ],
          ),
          style: TextStyle(color: n.mut),
        ),
        const SizedBox(height: 10),
        step(1, const [
          TextSpan(text: 'Mở Claude (claude.ai hoặc app Claude) → '),
          TextSpan(text: 'Cài đặt → Connectors (Kết nối)', style: b),
          TextSpan(text: ' → '),
          TextSpan(text: 'Thêm connector tuỳ chỉnh', style: b),
          TextSpan(text: '.'),
        ]),
        step(2, [
          const TextSpan(text: 'Đặt tên '),
          const TextSpan(text: 'NeoBusiness', style: b),
          const TextSpan(text: ', dán địa chỉ: '),
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(6)),
              child: SelectableText(url, style: const TextStyle(fontFamily: 'monospace', fontSize: 13)),
            ),
          ),
          const TextSpan(text: ' '),
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Btn(
              'Chép',
              icon: 'copy',
              iconSize: 14,
              small: true,
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: url));
                if (mounted) adminToast(context, 'Đã chép địa chỉ');
              },
            ),
          ),
        ]),
        step(3, const [TextSpan(text: 'Bấm Kết nối, đăng nhập NeoBusiness, chọn công ty rồi bấm '), TextSpan(text: 'Cho phép', style: b), TextSpan(text: '.')]),
        step(4, const [TextSpan(text: 'Trong cuộc trò chuyện, hỏi ví dụ: “Tóm tắt việc đang trễ hạn của công ty”.')]),
        subH(context, 'Đang kết nối'),
        if (grants.isEmpty) Text('Chưa có kết nối nào.', style: TextStyle(color: n.mut)),
        for (final g in grants)
          // .pay
          Container(
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(10)),
            child: Row(
              children: [
                NeoIcon('sparkle', size: 14, color: n.good),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: '${g['client']}', style: b),
                        TextSpan(text: ' · ${g['company']} · từ ${hrDate(g['createdAt'] as int)}${g['lastUsed'] != null ? ' · dùng lần cuối ${hrWhen(g['lastUsed'] as int)}' : ''}'),
                      ],
                    ),
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
                const SizedBox(width: 8),
                Btn(
                  _sure.contains(g['id']) ? 'Bấm lần nữa để ngắt' : 'Ngắt kết nối',
                  small: true,
                  kind: _sure.contains(g['id']) ? BtnKind.danger : BtnKind.normal,
                  onTap: () async {
                    if (!_sure.contains(g['id'])) {
                      setState(() => _sure.add(g['id'] as Object));
                      return adminToast(context, 'Bấm lần nữa để ngắt kết nối');
                    }
                    if (await tryApi(context, () => s.api.post('/api/me/ai-grants/${g['id']}/revoke'), 'Đã ngắt kết nối')) _loadAi();
                  },
                ),
              ],
            ),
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

  Widget _privacy(Neo n, bool wide) {
    final data = WPanel(
      title: 'Dữ liệu của tôi',
      titleGap: 4,
      children: [
        Text('Tải về toàn bộ dữ liệu cá nhân của bạn (hồ sơ, tin nhắn, chấm công, đơn từ, công việc, điểm…) dưới dạng tệp JSON.', style: TextStyle(color: n.mut)),
        const SizedBox(height: 12),
        Wrap(
          spacing: 4,
          runSpacing: 8,
          children: [
            Btn('Tải dữ liệu của tôi', icon: 'download', onTap: _export, fg: context.neo.acct), // web: <a class="btn"> mang màu liên kết
            Btn('Đọc chính sách quyền riêng tư', icon: 'shield', onTap: () => showPrivacyPolicy(context)),
          ],
        ),
      ],
    );
    // .panel.danger-zone: viền đỏ nhạt, tiêu đề đỏ
    final del = Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: n.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Neo.mix(n.bad, .4, n.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Xoá tài khoản',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: n.bad, height: 1.3),
          ),
          const SizedBox(height: 4),
          Text(
            'Xoá vĩnh viễn tin nhắn riêng, tệp cá nhân, ảnh và thông tin hồ sơ. Hồ sơ công việc (chấm công, đơn từ, việc, hợp đồng, tin trong kênh) được công ty giữ lại và hiện tên "Người dùng đã xoá". Không khôi phục được.',
            style: TextStyle(color: n.mut),
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Fl('Mật khẩu hiện tại', TextField(controller: _delPw, obscureText: true, style: flText, decoration: flInput(context))),
                  const SizedBox(height: 12),
                  Fl('Gõ chữ XOÁ để xác nhận', TextField(controller: _delOk, style: flText, decoration: flInput(context))),
                  const SizedBox(height: 12),
                  Btn(
                    'Xoá tài khoản của tôi',
                    icon: 'trash',
                    iconSize: 15,
                    kind: BtnKind.danger,
                    onTap: () => _run(() async {
                      await s.api.post('/api/me/delete', {'password': _delPw.text, 'confirm': _delOk.text});
                      if (mounted) adminToast(context, 'Đã xoá tài khoản');
                      await s.logout();
                    }),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    // section.danger-zone có margin-top 16 (cột đơn); hai cột thì bỏ
    return wide ? panelPair(true, data, del) : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [data, const SizedBox(height: 34), del]);
  }

  // ---------------------------------------------------------------- Giao diện và thông báo
  Widget _look(Neo n, bool wide) {
    final theme = s.theme;
    // label.pick: khung viền 2 (đang chọn: đỏ), ô xem trước .pv 150×90 ba cột
    Widget pv(bool dark) {
      final cols = dark ? const [Color(0xFF08090C), Color(0xFF14171D), Color(0xFF1A1E26)] : const [Colors.white, Colors.white, Color(0xFFEDF0F4)];
      Widget bar(int i, {double? w}) => Container(
        width: w,
        decoration: BoxDecoration(
          color: cols[i],
          borderRadius: BorderRadius.circular(5),
          border: !dark && i < 2 ? Border.all(color: const Color(0xFFE0E4EA)) : null,
        ),
      );
      return Container(
        width: 150,
        height: 90,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF0E1014) : const Color(0xFFF4F6F9),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: n.line),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            bar(0, w: 14),
            const SizedBox(width: 4),
            bar(1, w: 40),
            const SizedBox(width: 4),
            Expanded(child: bar(2)),
          ],
        ),
      );
    }

    // label.pick: khung viền 2 (đang chọn: đỏ), ô xem trước .pv 150×90 ba cột. "Theo máy" chỉ có trong app: nửa tối nửa sáng.
    Widget pick(String k, String label) {
      final on = theme == k;
      return Semantics(
        selected: on,
        button: true,
        child: GestureDetector(
          onTap: () async {
            if (k == 'system') {
              await s.api.setTheme('system');
              s.go(s.section); // báo cho app vẽ lại theo giao diện mới
            } else {
              await s.toggleTheme(k == 'light');
            }
          },
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: on ? n.acc : Colors.transparent, width: 2),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  k == 'system'
                      ? Stack(
                          children: [
                            pv(true),
                            Positioned(
                              right: 0,
                              top: 0,
                              bottom: 0,
                              child: ClipRect(
                                child: Align(alignment: Alignment.centerRight, widthFactor: .5, child: pv(false)),
                              ),
                            ),
                          ],
                        )
                      : pv(k == 'dark'),
                  const SizedBox(height: 8),
                  Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final mode = WPanel(
      title: 'Chế độ màu',
      titleGap: 4,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Wrap(spacing: 12, runSpacing: 12, children: [pick('dark', 'Tối'), pick('light', 'Sáng'), pick('system', 'Theo máy')]),
        ),
      ],
    );
    final fs = WPanel(
      title: 'Cỡ chữ tin nhắn',
      titleGap: 4,
      children: [
        webField(
          context,
          'Cỡ chữ',
          top: 10,
          webSelect<int>(
            context,
            _pref<int>('fs'),
            [
              for (final (k, v) in const [(14, 'Nhỏ'), (15, 'Vừa'), (17, 'Lớn'), (19, 'Rất lớn')]) (k, '$v (${k}px)'),
            ],
            (v) {
              _setPref('fs', v);
              if (v != null) msgFontSize.value = v.toDouble();
            },
          ),
        ),
      ],
    );
    final vol = _pref<int>('vol');
    final notify = _pref<bool>('notify');
    final sound = WPanel(
      title: 'Âm thanh hệ thống',
      titleGap: 4,
      children: [
        webFormRow([
          webField(
            context,
            'Bộ âm thanh',
            top: 10,
            webSelect<String>(context, sfxThemes.containsKey(_pref<String>('sfxTheme')) ? _pref<String>('sfxTheme') : 'bex', [
              for (final e in sfxThemes.entries) (e.key, e.value),
            ], (v) => _setPref('sfxTheme', v).then((_) => Sfx.play('done', force: true))),
          ),
          webField(
            context,
            'Âm lượng: $vol%',
            top: 10,
            SizedBox(
              height: 44,
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 4,
                  overlayShape: SliderComponentShape.noOverlay,
                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                  tickMarkShape: SliderTickMarkShape.noTickMark,
                  inactiveTrackColor: n.tx.withValues(alpha: .9),
                ),
                child: Slider(value: vol.toDouble(), min: 0, max: 100, divisions: 20, onChanged: (v) => _setPref('vol', v.round()), onChangeEnd: (_) => Sfx.play('done', force: true)),
              ),
            ),
          ),
        ], null),
        // .sfx-grid: ô nghe thử tối thiểu 160, cách 8
        Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 6),
          child: LayoutBuilder(
            builder: (context, c) {
              final cols = ((c.maxWidth + 8) / 168).floor().clamp(1, 99);
              final w = (c.maxWidth - 8 * (cols - 1)) / cols;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [for (final e in Sfx.names.entries) SizedBox(width: w, child: _SfxBtn(e.value, () => Sfx.play(e.key, force: true)))],
              );
            },
          ),
        ),
        swRow(context, 'Âm báo tin nhắn mới', 'Khi có tin ở kênh hoặc cuộc trò chuyện bạn không mở', _pref<bool>('sound'), (v) => _setPref('sound', v)),
        swRow(context, 'Thông báo trên màn hình', 'Báo tin nhắn riêng, ai đó nhắc tên bạn, việc được giao, kết quả duyệt.', notify, (v) => _setPref('notify', v), line: false),
        if (notify)
          Align(
            alignment: Alignment.centerRight,
            child: Btn('Gửi thông báo thử', icon: 'bell', iconSize: 14, small: true, onTap: () => s.notifier.show('NeoBusiness', 'Thông báo thử: bạn sẽ nhận được thông báo như thế này.', 'home')),
          ),
      ],
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [panelPair(wide, mode, fs), const SizedBox(height: 18), sound]);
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
        'video': {'width': 640, 'height': 360, if (_p?.getString('voice.cam') != null) 'deviceId': _p!.getString('voice.cam')},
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

  Widget _devPick(String kind, String key, String label, {Future<void> Function()? after, double top = 4}) {
    final opts = _devs.where((d) => d.kind == kind && d.deviceId.isNotEmpty && d.deviceId != 'default').toList();
    final cur = _p?.getString(key);
    return webField(
      context,
      label,
      top: top,
      webSelect<String?>(
        context,
        opts.any((d) => d.deviceId == cur) ? cur : null,
        key: ValueKey('$key|$cur|${opts.length}'),
        [
          (null, 'Mặc định của hệ thống'),
          for (final (i, d) in opts.indexed)
            (
              d.deviceId,
              d.label.isNotEmpty
                  ? d.label
                  : '${kind == 'audioinput'
                        ? 'Micro'
                        : kind == 'videoinput'
                        ? 'Camera'
                        : 'Loa'} ${i + 1}',
            ),
        ],
        (v) async {
          await _setPref(key, v);
          await after?.call();
        },
      ),
    );
  }

  // .vset .panel h2: ô .hic màu + tiêu đề
  Widget _vpanel(String icon, Color c, String title, List<Widget> children) => WPanel(
    titleWidget: Row(
      children: [
        hic(icon, c),
        const SizedBox(width: 10),
        Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
      ],
    ),
    titleGap: 4,
    children: children,
  );

  Widget _voice(Neo n, bool wide) {
    final testing = _mic != null;
    final faint = TextStyle(color: n.faint, fontSize: 12);
    final mic = _vpanel('mic', const Color(0xFF3D8BFF), 'Micro', [
      _devPick(
        'audioinput',
        'voice.mic',
        'Thiết bị đầu vào',
        after: () async {
          if (_mic == null) return;
          await _micStop();
          await _micStart();
        },
      ),
      const SizedBox(height: 14),
      // .meter
      Semantics(
        label: 'Mức âm micro',
        value: '${(_level * 100).round()}%',
        child: Container(
          height: 10,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(5)),
          child: FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: _level.clamp(0, 1),
            child: DecoratedBox(
              decoration: BoxDecoration(color: _level > .05 ? n.good : n.neut, borderRadius: BorderRadius.circular(5)),
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          Btn.primary(
            testing ? 'Dừng thử' : 'Thử micro',
            onTap: () async {
              testing ? await _micStop() : await _micStart();
              if (mounted) setState(() {});
            },
          ),
          Btn(
            _monitor ? 'Thôi nghe lại' : 'Nghe lại giọng mình',
            icon: 'head',
            onTap: testing
                ? () => setState(() {
                    _monitor = !_monitor;
                    _echo?.enabled = _monitor;
                  })
                : null,
          ),
        ],
      ),
      const SizedBox(height: 8),
      Text('Nói thử: thanh chuyển xanh là mọi người nghe được bạn. Đeo tai nghe khi nghe lại giọng mình.', style: faint),
    ]);
    final spk = _vpanel('head', const Color(0xFFA35BF0), 'Loa / tai nghe', [
      _devPick(
        'audiooutput',
        'voice.spk',
        'Thiết bị đầu ra',
        after: () async {
          final id = _p?.getString('voice.spk');
          if (id != null) await Helper.selectAudioOutput(id).catchError((_) {});
        },
      ),
      const SizedBox(height: 14),
      Align(
        alignment: Alignment.centerLeft,
        child: Btn('Phát âm thanh thử', icon: 'speaker', onTap: () => Sfx.play('join', force: true)),
      ),
      const SizedBox(height: 6),
      swRow(context, 'Âm báo vào / rời phòng', 'Tiếng chuông khi có người vào hoặc rời', _pref<bool>('voice.joinTone'), (v) => _setPref('voice.joinTone', v), line: false),
    ]);
    // .ai-card: nền xanh ngọc nhạt, ô minh hoạ 64 chuyển màu
    final ai = Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: n.line),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Neo.mix(const Color(0xFF14A38B), .14, n.card), n.card], stops: const [0, .6]),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 64,
            height: 64,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF34D399), Color(0xFF0E9F8F)]),
              boxShadow: const [BoxShadow(color: Color(0x5914A38B), blurRadius: 20, offset: Offset(0, 8))],
            ),
            child: const NeoIcon('wave', size: 30, stroke: 2.6, color: Colors.white),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text('Lọc ồn AI', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                    const WChip('RNNoise', tone: 'acc'),
                  ],
                ),
                const SizedBox(height: 4),
                Text('Lọc tiếng quạt, điều hoà, bàn phím, ồn văn phòng nhưng giữ giọng nói. Bản web dùng mạng nơ-ron RNNoise; app dùng bộ lọc ồn mạnh của WebRTC.', style: TextStyle(color: n.mut)),
                const SizedBox(height: 4),
                swRow(context, 'Bật lọc ồn AI', 'Khi bật, khử tiếng ồn cơ bản tự tắt để không lọc hai lần', _pref<bool>('voice.ai'), (v) => _setPref('voice.ai', v), line: false, pad: 6),
              ],
            ),
          ),
        ],
      ),
    );
    final camR = _camR;
    final mirror = _pref<bool>('voice.mirror');
    final cam = _vpanel('video', const Color(0xFF14A38B), 'Camera', [
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Wrap(
          spacing: 20,
          runSpacing: 16,
          children: [
            // .cam-prev: 16:9, tối đa 420, nền tối chuyển màu
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Container(
                  width: double.infinity,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF1A1E26), Color(0xFF0B0D11)]),
                  ),
                  child: camR != null
                      ? RTCVideoView(camR, mirror: mirror, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)
                      : const Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            NeoIcon('videoOff', size: 28, color: Color(0xFF7C8594)),
                            SizedBox(height: 6),
                            Text('Camera đang tắt', style: TextStyle(color: Color(0xFF7C8594), fontSize: 13)),
                          ],
                        ),
                ),
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 260, maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _devPick(
                    'videoinput',
                    'voice.cam',
                    'Thiết bị camera',
                    top: 0,
                    after: () async {
                      if (_camR == null) return;
                      await _camStop();
                      await _camStart();
                    },
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Btn.primary(
                      camR != null ? 'Tắt xem trước' : 'Bật xem trước',
                      icon: camR != null ? 'videoOff' : 'video',
                      onTap: () async {
                        camR != null ? await _camStop() : await _camStart();
                        if (mounted) setState(() {});
                      },
                    ),
                  ),
                  swRow(context, 'Lật ảnh của tôi như soi gương', 'Chỉ bạn thấy bị lật; người khác vẫn thấy đúng chiều', mirror, (v) => _setPref('voice.mirror', v), line: false),
                  const SizedBox(height: 4),
                  Text('Bật camera trong phòng thoại bằng nút camera. Camera gửi ở 640×360 để tiết kiệm mạng.', style: faint),
                ],
              ),
            ),
          ],
        ),
      ),
    ]);
    final ai2 = _pref<bool>('voice.ai');
    final proc = _vpanel('gear', const Color(0xFFE0884F), 'Xử lý giọng nói', [
      if (!ai2) swRow(context, 'Khử tiếng ồn cơ bản', 'Lọc ồn cơ bản, dùng khi tắt lọc ồn AI', _pref<bool>('voice.ns'), (v) => _setPref('voice.ns', v)),
      swRow(context, 'Khử tiếng vọng', 'Nên bật khi dùng loa ngoài thay vì tai nghe', _pref<bool>('voice.ec'), (v) => _setPref('voice.ec', v)),
      swRow(context, 'Tự cân bằng âm lượng', 'Tự chỉnh to nhỏ khi bạn nói gần hoặc xa micro', _pref<bool>('voice.agc'), (v) => _setPref('voice.agc', v), line: false),
    ]);
    // .vset: lưới hai cột (vùng hẹp ≤ 980: một cột), cách 18
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        panelPair(wide, mic, spk),
        const SizedBox(height: 18),
        ai,
        const SizedBox(height: 18),
        cam,
        const SizedBox(height: 18),
        proc,
        const SizedBox(height: 18),
        Text('Âm thanh và hình đi thẳng giữa các máy, tối đa ${s.boot['voiceMax'] ?? 25} người một phòng. Thiết bị chọn ở đây được dùng ở lần vào phòng thoại tiếp theo.', style: faint),
      ],
    );
  }
}

/// .sfx-btn: nghe thử một âm (cao 40, nền --bg, viền --line; rê chuột viền đỏ chữ --acct).
class _SfxBtn extends StatefulWidget {
  const _SfxBtn(this.label, this.onTap);
  final String label;
  final VoidCallback onTap;
  @override
  State<_SfxBtn> createState() => _SfxBtnState();
}

class _SfxBtnState extends State<_SfxBtn> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final fg = _hover ? n.acct : n.tx;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: n.bg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _hover ? n.acc : n.line),
          ),
          child: Row(
            children: [
              NeoIcon('speaker', size: 16, color: fg),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: fg),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Hộp "Quyền riêng tư" (privacy-read của web).
Future<void> showPrivacyPolicy(BuildContext context) => showPrivacy(context);
