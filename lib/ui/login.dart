import 'dart:async';
import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../deeplink.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart';
import 'personal.dart';
import 'scan.dart';

/// Lấy (loại, mã) từ link dán vào: `/join/mã-mời`, `/reset/mã-đặt-lại`, `/ql/mã-đăng-nhập-QR`, hoặc mã trần.
/// Mã trần đoán theo độ dài máy chủ tạo: mời 8 ký tự, QR 16, đặt lại mật khẩu 43.
(String, String)? parseLink(String text) {
  final v = text.trim();
  final m = RegExp(r'/(join|reset|ql)/([A-Za-z0-9_-]{6,})').firstMatch(v);
  if (m != null) return (m.group(1)!, m.group(2)!);
  if (!RegExp(r'^[A-Za-z0-9_-]{6,}$').hasMatch(v)) return null;
  return (v.length >= 20 ? 'reset' : v.length == 16 ? 'ql' : 'join', v);
}

Future<void> openWeb(Store s, String path) => launchUrl(Uri.parse(s.api.abs(path)), mode: LaunchMode.externalApplication);

/// Khung trang đăng nhập giống .auth của web: thanh thương hiệu + nút giao diện, thẻ giữa màn hình, "Powered by NEOWORLD".
class AuthFrame extends StatelessWidget {
  const AuthFrame({super.key, required this.store, required this.child, this.side});
  final Store store;
  final Widget child;
  final Widget? side; // cột mã QR bên phải (điện thoại: xuống dưới)

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 12, 0),
              child: Row(
                children: [
                  ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.asset('assets/icon.png', width: 30, height: 30)),
                  const SizedBox(width: 10),
                  const Wordmark(size: 19),
                  const Spacer(),
                  IconButton(
                    tooltip: dark ? 'Giao diện sáng' : 'Giao diện tối',
                    onPressed: () => store.toggleTheme(dark),
                    icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined, color: n.mut),
                  ),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: (box.maxHeight - 40).clamp(0, double.infinity)),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            constraints: BoxConstraints(maxWidth: side != null ? 800 : 480),
                            padding: EdgeInsets.all(box.maxWidth < 700 ? 22 : 32),
                            decoration: BoxDecoration(color: n.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: n.line)),
                            child: LayoutBuilder(builder: (context, c) {
                              final form = AutofillGroup(child: child);
                              if (side == null) return form;
                              if (c.maxWidth < 600) {
                                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                  form,
                                  const SizedBox(height: 22),
                                  Divider(height: 1, color: n.line),
                                  const SizedBox(height: 22),
                                  side!,
                                ]);
                              }
                              return Row(children: [
                                Expanded(child: form),
                                const SizedBox(width: 32),
                                Container(
                                  width: 283,
                                  padding: const EdgeInsets.only(left: 32),
                                  decoration: BoxDecoration(border: Border(left: BorderSide(color: n.line))),
                                  child: side,
                                ),
                              ]);
                            }),
                          ),
                          const SizedBox(height: 22),
                          Text('POWERED BY NEOWORLD', style: TextStyle(fontSize: 11, letterSpacing: .6, color: n.faint, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Đăng nhập, mã 2 lớp, đăng nhập bằng mã QR, tạo tài khoản (cá nhân / doanh nghiệp), quên + đặt lại mật khẩu,
/// đổi mật khẩu tạm, thiết lập máy chủ lần đầu. Giống renderLogin / renderSignup / renderForgot / renderReset /
/// renderMustChange / renderSetup của web.
class LoginScreen extends StatefulWidget {
  const LoginScreen(this.store, {super.key, this.resetToken});
  final Store store;
  final String? resetToken; // mở từ link đặt lại mật khẩu khi đã đăng nhập ([ResetPage])
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  Store get s => widget.store;
  final _email = TextEditingController();
  final _pw = TextEditingController();
  final _pw2 = TextEditingController();
  final _code = TextEditingController();
  final _name = TextEditingController();
  final _company = TextEditingController();
  final _setupName = TextEditingController(text: 'Quản trị NeoBusiness');
  late final _server = TextEditingController(text: s.api.baseUrl);
  String _view = 'login'; // login | signup | forgot | forgotSent | reset
  bool _biz = false, _agree = false, _busy = false, _showServer = false;
  String _pos = 'chu_tich';
  Map? _reset; // {valid, kind, email, name} của link đặt lại mật khẩu đang mở
  String? _resetToken, _err;

  bool get _qrOn => !(Platform.isAndroid || Platform.isIOS); // mã QR để điện thoại quét: chỉ hiện trên máy tính

  @override
  void initState() {
    super.initState();
    linkRequest.addListener(_onLink);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final t = widget.resetToken;
      t != null ? _openReset(t) : _onLink(); // link nhận trước khi trang này hiện (mở app bằng link)
    });
  }

  // Link hệ điều hành chuyển tới lúc chưa đăng nhập (xem DeepLinks).
  void _onLink() {
    final l = linkRequest.value;
    if (l == null || widget.resetToken != null || !mounted) return;
    linkRequest.value = null;
    _openLink(l);
  }

  @override
  void dispose() {
    linkRequest.removeListener(_onLink);
    for (final c in [_email, _pw, _pw2, _code, _name, _company, _setupName, _server]) {
      c.dispose();
    }
    super.dispose();
  }

  void _to(String v) {
    if (widget.resetToken != null) {
      Navigator.of(context).maybePop(); // màn đặt mật khẩu mở đè lên app: rời màn là đóng
      return;
    }
    setState(() {
      _view = v;
    _err = null;
      _pw.clear();
      _pw2.clear();
    });
  }

  Future<void> _run(Future<void> Function() f) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _err = null;
      s.error = null;
    });
    try {
      await f();
    } on ApiError catch (e) {
      _err = e.message;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _applyServer() async {
    final v = _server.text.trim();
    if (v == s.api.baseUrl) return;
    await s.api.setServer(v.isEmpty ? Api.defaultServer : v);
    _server.text = s.api.baseUrl;
    await s.refresh(); // máy chủ mới có thể còn trống (thiết lập lần đầu)
    if (s.error != null) throw ApiError(0, s.error!);
  }

  Future<void> _login() => _run(() async {
    if (_showServer) await _applyServer();
    if (_email.text.trim().isEmpty || _pw.text.isEmpty) throw ApiError(400, 'Nhập email và mật khẩu');
    await s.login(_email.text, _pw.text);
  });

  Future<void> _otp() => _run(() async {
    try {
      await s.otp(_code.text);
    } finally {
      _code.clear();
    }
  });

  Future<void> _signup() => _run(() async {
    if (!_agree) throw ApiError(400, 'Cần đồng ý điều khoản để tạo tài khoản');
    final biz = _bizOn && _biz;
    await s.api.post('/api/signup', {
      'accountType': biz ? 'business' : 'personal',
      if (biz) 'company': _company.text,
      if (biz) 'position': _pos,
      'name': _name.text,
      'email': _email.text.trim(),
      'password': _pw.text,
    });
    await s.refresh();
  });

  Future<void> _forgot() => _run(() async {
    final r = await s.api.post('/api/forgot', {'email': _email.text.trim()}) as Map;
    _reset = {'mail': r['mail'] == true};
    _view = 'forgotSent';
  });

  Future<void> _openReset(String token) => _run(() async {
    Map info = {'valid': false};
    try {
      info = await s.api.get('/api/reset/$token') as Map;
    } on ApiError catch (e) {
      if (e.status == 0) rethrow;
    }
    _reset = info;
    _resetToken = token;
    _pw.clear();
    _pw2.clear();
    _view = 'reset';
  });

  Future<void> _saveReset() => _run(() async {
    if (_pw.text != _pw2.text) throw ApiError(400, 'Hai mật khẩu chưa khớp');
    final r = await s.api.post('/api/reset', {'token': _resetToken, 'password': _pw.text}) as Map;
    final pw = _pw.text;
    if (widget.resetToken != null && mounted) {
      Navigator.of(context).pop();
      await s.login('${r['email']}', pw).catchError((_) {}); // như web: đặt xong thì vào bằng tài khoản vừa đặt
      return;
    }
    _view = 'login';
    _email.text = '${r['email']}';
    try {
      await s.login('${r['email']}', pw);
    } on ApiError {
      _pw.clear(); // đặt xong nhưng chưa vào được: để người dùng đăng nhập tay
    }
  });

  Future<void> _mustChange() => _run(() async {
    await s.api.post('/api/me/password', {'current': _pw.text, 'next': _pw2.text});
    _pw.clear();
    _pw2.clear();
    await s.refresh();
  });

  Future<void> _setup() => _run(() async {
    await s.api.post('/api/platform/setup', {'name': _setupName.text, 'email': _email.text.trim(), 'password': _pw.text});
    await s.refresh();
  });

  bool get _bizOn => s.state['signupBusiness'] == true && s.pendingJoin == null;

  /// "Có link mời / link đặt lại mật khẩu?": thay cho mở link /join/…, /reset/… trên trình duyệt.
  Future<void> _pasteLink() async {
    final c = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Mở link NeoBusiness'),
        content: SizedBox(
          width: 420,
          child: linkField(d, c, const InputDecoration(labelText: 'Dán link mời hoặc link đặt lại mật khẩu', hintText: 'https://bexbusiness.xyz/join/…')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('Huỷ')),
          FilledButton(onPressed: () => Navigator.pop(d, c.text), child: const Text('Tiếp tục')),
        ],
      ),
    );
    c.dispose();
    if (text == null || !mounted) return;
    final p = parseLink(text);
    if (p == null) return setState(() => _err = 'Link chưa đúng. Link có dạng …/join/xxxxxx hoặc …/reset/xxxx');
    await _openLink(p);
  }

  Future<void> _openLink((String, String) p) async {
    switch (p.$1) {
      case 'reset':
        await _openReset(p.$2);
      case 'ql':
        setState(() => _err = 'Đây là mã đăng nhập cho máy khác. Đăng nhập app này trước, app sẽ hỏi bạn xác nhận cho máy kia.');
      default:
        final signup = await askJoin(context, s, p.$2);
        if (signup != null && mounted) _to(signup ? 'signup' : 'login');
    }
  }

  // ---------------------------------------------------------------- các mảnh giao diện
  Widget _head(String title, [String? sub]) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Column(children: [
      Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, height: 1.2)),
      if (sub != null) ...[const SizedBox(height: 8), Text(sub, textAlign: TextAlign.center, style: TextStyle(color: context.neo.mut, height: 1.4))],
    ]),
  );

  Widget _field(TextEditingController c, String label, {bool pw = false, bool focus = false, TextInputType? type, Iterable<String>? hints, VoidCallback? submit}) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: c,
      obscureText: pw,
      autofocus: focus,
      keyboardType: type,
      autofillHints: hints,
      decoration: InputDecoration(labelText: label),
      textInputAction: submit == null ? TextInputAction.next : TextInputAction.done,
      onSubmitted: submit == null ? null : (_) => submit(),
    ),
  );

  Widget _button(String label, VoidCallback onTap) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: FilledButton(
      onPressed: _busy ? null : onTap,
      child: _busy ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : Text(label),
    ),
  );

  Widget _link(String text, VoidCallback onTap) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(4),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(text, style: TextStyle(color: context.neo.acct, fontWeight: FontWeight.w600, fontSize: 13)),
    ),
  );

  Widget _fine(List<Widget> parts) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      children: [
        for (final (i, w) in parts.indexed) ...[if (i > 0) Text('·', style: TextStyle(color: context.neo.faint)), w],
      ],
    ),
  );

  Widget _error() {
    final e = _err ?? (_view == 'login' ? s.error : null);
    if (e == null) return const SizedBox.shrink();
    final n = context.neo;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.error_outline, size: 18, color: n.bad),
        const SizedBox(width: 8),
        Expanded(child: Text(e, style: TextStyle(color: n.bad))),
      ]),
    );
  }

  Widget _serverBox() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    if (_showServer)
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: TextField(
          controller: _server,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(
            labelText: 'Máy chủ',
            helperText: 'Để trống để dùng bexbusiness.xyz',
            suffixIcon: IconButton(tooltip: 'Dùng máy chủ này', icon: const Icon(Icons.check), onPressed: () => _run(_applyServer)),
          ),
          onSubmitted: (_) => _run(_applyServer),
        ),
      ),
    Align(
      child: TextButton(
        onPressed: () => setState(() => _showServer = !_showServer),
        child: Text(_showServer ? 'Ẩn máy chủ' : 'Máy chủ khác', style: TextStyle(color: context.neo.mut, fontSize: 13)),
      ),
    ),
  ]);

  // ---------------------------------------------------------------- các màn
  Widget _loginView() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    _head('Chào mừng quay lại', s.pendingJoin != null ? 'Đăng nhập (hoặc tạo tài khoản cá nhân) để tham gia công ty đã mời bạn.' : 'Đăng nhập vào NeoBusiness.'),
    _field(_email, 'Email', focus: true, type: TextInputType.emailAddress, hints: const [AutofillHints.email]),
    _field(_pw, 'Mật khẩu', pw: true, hints: const [AutofillHints.password], submit: _login),
    _error(),
    _button('Đăng nhập', _login),
    _fine([_link('Quên mật khẩu?', () => _to('forgot')), _link('Quyền riêng tư', () => showPrivacy(context))]),
    _fine([Text('Chưa có tài khoản?', style: TextStyle(color: context.neo.faint, fontSize: 13)), _link('Tạo tài khoản (cá nhân hoặc doanh nghiệp)', () => _to('signup'))]),
    _fine([_link('Có link mời hoặc link đặt lại mật khẩu?', _pasteLink)]),
    _serverBox(),
  ]);

  Widget _otpView() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    _head('Xác thực 2 lớp', 'Nhập mã 6 số trong ứng dụng xác thực trên điện thoại.'),
    TextField(
      controller: _code,
      autofocus: true,
      keyboardType: TextInputType.number,
      maxLength: 6,
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 24, letterSpacing: 10, fontWeight: FontWeight.w700),
      decoration: const InputDecoration(counterText: '', hintText: '000000'),
      autofillHints: const [AutofillHints.oneTimeCode],
      onChanged: (v) {
        if (v.replaceAll(RegExp(r'\D'), '').length == 6) _otp(); // đủ 6 số thì tự gửi như web
      },
      onSubmitted: (_) => _otp(),
    ),
    const SizedBox(height: 12),
    _error(),
    _button('Xác nhận', _otp),
    _fine([_link('← Đăng nhập lại', s.logout)]),
  ]);

  Widget _choice(bool biz) {
    final n = context.neo;
    final on = _biz == biz;
    return Material(
      color: on ? Color.alphaBlend(n.acc.withValues(alpha: .12), n.card2) : n.card2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: on ? n.acc : n.line, width: 1.5)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _biz = biz),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(biz ? Icons.business_outlined : Icons.person_outline, size: 20, color: on ? n.acct : n.mut),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(biz ? 'Doanh nghiệp' : 'Cá nhân', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
                const SizedBox(height: 2),
                Text(
                  biz ? 'Lập công ty, mời nhân viên, chấm công, giao việc.' : 'Đi làm, cộng tác viên, tìm việc. Vào công ty bằng link mời.',
                  style: TextStyle(fontSize: 12, color: n.mut, height: 1.35),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _signupView() {
    final n = context.neo;
    final biz = _bizOn && _biz;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _head(
        'Tạo tài khoản NeoBusiness',
        s.pendingJoin != null
            ? 'Tạo tài khoản cá nhân rồi gửi yêu cầu tham gia công ty đã mời bạn.'
            : _bizOn
            ? 'Đổi hoặc thêm công ty bất cứ lúc nào.'
            : 'Nhân viên tạo tài khoản ở đây rồi dùng link mời của công ty để vào.',
      ),
      if (_bizOn)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: LayoutBuilder(
            builder: (context, c) => c.maxWidth < 400
                ? Column(children: [_choice(false), const SizedBox(height: 10), _choice(true)])
                : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: _choice(false)), const SizedBox(width: 10), Expanded(child: _choice(true))]),
          ),
        ),
      if (biz) ...[
        _field(_company, 'Tên công ty *'),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: DropdownButtonFormField<String>(
            initialValue: _pos,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Chức vụ của bạn *'),
            items: [for (final k in leadPositions) DropdownMenuItem(value: k, child: Text(positions[k]!))],
            onChanged: (v) => setState(() => _pos = v ?? _pos),
          ),
        ),
      ],
      _field(_name, 'Họ và tên *', focus: !biz, hints: const [AutofillHints.name]),
      _field(_email, 'Email đăng nhập *', type: TextInputType.emailAddress, hints: const [AutofillHints.email]),
      _field(_pw, 'Mật khẩu (ít nhất 8 ký tự) *', pw: true, hints: const [AutofillHints.newPassword], submit: _signup),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Checkbox(value: _agree, onChanged: (v) => setState(() => _agree = v == true)),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 4, children: [
              Text('Tôi đồng ý với', style: TextStyle(color: n.mut)),
              _link('Điều khoản sử dụng', () => openWeb(s, '/dieu-khoan')),
              Text('và', style: TextStyle(color: n.mut)),
              _link('Chính sách bảo mật', () => openWeb(s, '/dieu-khoan#bao-mat')),
              Text('của NeoBusiness.', style: TextStyle(color: n.mut)),
            ]),
          ),
        ),
      ]),
      const SizedBox(height: 8),
      _error(),
      _button(biz ? 'Tạo tài khoản và công ty' : 'Tạo tài khoản cá nhân', _signup),
      _fine([_link('← Đã có tài khoản? Đăng nhập', () => _to('login'))]),
    ]);
  }

  Widget _forgotView() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    _head('Quên mật khẩu', 'Nhập email đăng nhập. Nếu email có trong hệ thống, bạn sẽ nhận đường dẫn đặt lại mật khẩu (hết hạn sau 30 phút).'),
    _field(_email, 'Email', focus: true, type: TextInputType.emailAddress, hints: const [AutofillHints.email], submit: _forgot),
    _error(),
    _button('Gửi đường dẫn', _forgot),
    _fine([_link('Đã có link đặt lại? Dán vào đây', _pasteLink)]),
    _fine([_link('← Quay lại đăng nhập', () => _to('login'))]),
  ]);

  Widget _forgotSentView() {
    final n = context.neo;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _head('Kiểm tra hộp thư'),
      Text(
        _reset?['mail'] == true ? 'Nếu ${_email.text.trim()} có tài khoản, thư đặt lại mật khẩu đang trên đường tới. Xem cả mục Thư rác.' : 'Máy chủ này chưa cài gửi email.',
        textAlign: TextAlign.center,
        style: TextStyle(color: n.mut, height: 1.4),
      ),
      const SizedBox(height: 10),
      Text('Không nhận được thư? Nhờ quản trị viên công ty vào Quản trị > Tài khoản bấm Cấp lại mật khẩu.', textAlign: TextAlign.center, style: TextStyle(color: n.mut, height: 1.4)),
      _fine([_link('Dán link đặt lại mật khẩu', _pasteLink)]),
      _fine([_link('← Quay lại đăng nhập', () => _to('login'))]),
    ]);
  }

  Widget _resetView() {
    final r = _reset ?? {};
    if (r['valid'] != true) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _head('Đường dẫn đã hết hạn', 'Đường dẫn đặt mật khẩu chỉ dùng được một lần và có thời hạn. Hãy yêu cầu đường dẫn mới.'),
        _button('Yêu cầu đường dẫn mới', () => _to('forgot')),
        _fine([_link('← Đăng nhập', () => _to('login'))]),
      ]);
    }
    final invite = r['kind'] == 'invite';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _head(invite ? 'Chào ${r['name']}!' : 'Đặt mật khẩu mới', '${invite ? 'Đặt mật khẩu để bắt đầu dùng NeoBusiness. ' : ''}Tài khoản: ${r['email']}'),
      _field(_pw, 'Mật khẩu mới (ít nhất 8 ký tự)', pw: true, focus: true, hints: const [AutofillHints.newPassword]),
      _field(_pw2, 'Nhập lại', pw: true, hints: const [AutofillHints.newPassword], submit: _saveReset),
      _error(),
      _button('Lưu mật khẩu', _saveReset),
      _fine([_link('← Đăng nhập', () => _to('login'))]),
    ]);
  }

  Widget _mustChangeView() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    _head('Đặt mật khẩu mới', 'Bạn đang dùng mật khẩu tạm do quản trị viên cấp. Hãy đặt mật khẩu của riêng bạn.'),
    _field(_pw, 'Mật khẩu tạm', pw: true, focus: true, hints: const [AutofillHints.password]),
    _field(_pw2, 'Mật khẩu mới (ít nhất 8 ký tự)', pw: true, hints: const [AutofillHints.newPassword], submit: _mustChange),
    _error(),
    _button('Lưu và vào NeoBusiness', _mustChange),
    _fine([_link('Đăng xuất', s.logout)]),
  ]);

  Widget _setupView() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    _head(
      'Thiết lập máy chủ NeoBusiness',
      'Lần đầu chạy: tạo tài khoản quản trị nền tảng. Tài khoản này chỉ dùng để quản trị (duyệt xác minh, đổi gói, sao lưu), không thuộc công ty nào. Công ty của bạn đăng ký sau như mọi doanh nghiệp.',
    ),
    _field(_setupName, 'Tên hiển thị *'),
    _field(_email, 'Email đăng nhập (dùng riêng cho quản trị) *', type: TextInputType.emailAddress, hints: const [AutofillHints.email]),
    _field(_pw, 'Mật khẩu (ít nhất 8 ký tự) *', pw: true, hints: const [AutofillHints.newPassword], submit: _setup),
    _error(),
    _button('Tạo tài khoản quản trị', _setup),
    Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text('Sau đó bật xác thực 2 lớp (bắt buộc để dùng Quản lý nền tảng).', style: TextStyle(color: context.neo.faint, fontSize: 13)),
    ),
    _serverBox(),
  ]);

  @override
  Widget build(BuildContext context) {
    final (Widget body, bool qr) = switch (s.phase) {
      Phase.setup => (_setupView(), false),
      Phase.needOtp => (_otpView(), _qrOn),
      Phase.mustChange => (_mustChangeView(), false),
      _ => switch (_view) {
        'signup' => (_signupView(), false),
        'forgot' => (_forgotView(), false),
        'forgotSent' => (_forgotSentView(), false),
        'reset' => (_resetView(), false),
        _ => (_loginView(), _qrOn),
      },
    };
    return AuthFrame(store: s, side: qr ? QrLoginBox(s, key: ValueKey(s.api.baseUrl)) : null, child: body);
  }
}

/// Màn đặt lại mật khẩu mở từ link khi đang đăng nhập (renderReset của web chạy cả khi đã đăng nhập).
class ResetPage extends StatelessWidget {
  const ResetPage(this.store, this.token, {super.key});
  final Store store;
  final String token;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Đặt mật khẩu')),
    body: LoginScreen(store, resetToken: token),
  );
}

/// Chức vụ Ban lãnh đạo (POS_LEAD của web) cho người lập công ty.
const leadPositions = ['chu_tich', 'pho_chu_tich', 'tong_giam_doc', 'pho_tong_giam_doc', 'thanh_vien_bld'];

/// Cột "Đăng nhập bằng mã QR" (qrLoginBox của web): máy tính hiện mã, điện thoại đã đăng nhập quét rồi bấm Đồng ý.
class QrLoginBox extends StatefulWidget {
  const QrLoginBox(this.store, {super.key});
  final Store store;
  @override
  State<QrLoginBox> createState() => _QrLoginBoxState();
}

class _QrLoginBoxState extends State<QrLoginBox> {
  Map? _r; // {id, secret, ttl, url}
  String _status = 'loading'; // loading | pending | scanned | denied | expired | error
  String? _msg;
  Timer? _t;
  DateTime _started = DateTime.now();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    _t?.cancel();
    setState(() => _status = 'loading');
    try {
      _r = await widget.store.api.post('/api/qrlogin') as Map;
      _started = DateTime.now();
      _status = 'pending';
      _t = Timer(const Duration(seconds: 2), _poll);
    } on ApiError catch (e) {
      _status = 'error';
      _msg = e.message;
    }
    if (mounted) setState(() {});
  }

  Future<void> _poll() async {
    final r = _r;
    if (!mounted || r == null) return;
    Map st;
    try {
      st = await widget.store.api.get('/api/qrlogin/${r['id']}?s=${Uri.encodeQueryComponent('${r['secret']}')}') as Map;
    } catch (_) {
      st = {'status': 'pending'};
    }
    if (!mounted) return;
    if (st['status'] == 'approved') return widget.store.refresh(); // máy chủ đã gắn cookie phiên vào câu trả lời này
    final late = DateTime.now().difference(_started).inMilliseconds > ((r['ttl'] ?? 120000) as num);
    setState(() => _status = st['status'] == 'denied' ? 'denied' : (st['status'] == 'expired' || late) ? 'expired' : st['scanned'] == true ? 'scanned' : 'pending');
    if (_status == 'pending' || _status == 'scanned') _t = Timer(const Duration(seconds: 2), _poll);
  }

  String get _url {
    final r = _r!;
    final u = Uri.tryParse('${r['url']}');
    final local = u == null || u.host == 'localhost' || u.host == '127.0.0.1';
    return local ? '${widget.store.api.baseUrl}/ql/${r['id']}' : '${r['url']}';
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    Widget? over;
    if (_status == 'scanned') over = _over(Icons.smartphone, 'Đã quét', small: 'Bấm Đồng ý trên điện thoại');
    if (_status == 'denied') over = _over(Icons.close, 'Đã từ chối', retry: true);
    if (_status == 'expired') over = _over(Icons.schedule, 'Mã đã hết hạn', retry: true);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: 190,
        height: 190,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: _r != null && _status != 'error' ? Colors.white : n.card2, borderRadius: BorderRadius.circular(12)),
        child: _status == 'loading'
            ? const Center(child: SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 3)))
            : _status == 'error'
            ? Center(child: Text(_msg ?? '', textAlign: TextAlign.center, style: TextStyle(color: n.mut, fontSize: 13)))
            : Stack(fit: StackFit.expand, children: [CustomPaint(painter: QrPainter(_url)), ?over]),
      ),
      const SizedBox(height: 16),
      const Text('Đăng nhập bằng mã QR', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      const SizedBox(height: 6),
      Text.rich(
        TextSpan(children: [
          const TextSpan(text: 'Trên điện thoại đã đăng nhập NeoBusiness, mở camera quét mã này rồi bấm '),
          const TextSpan(text: 'Đồng ý', style: TextStyle(fontWeight: FontWeight.w700)),
          TextSpan(text: '. Hoặc trong app NeoBusiness trên điện thoại: Xác nhận đăng nhập bằng mã QR, nhập mã ${_r?['id'] ?? ''}.'),
        ]),
        textAlign: TextAlign.center,
        style: TextStyle(color: n.mut, fontSize: 14, height: 1.5),
      ),
    ]);
  }

  Widget _over(IconData icon, String title, {String? small, bool retry = false}) => ColoredBox(
    color: Colors.white.withValues(alpha: .92),
    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      Icon(icon, size: 28, color: const Color(0xFF141922)),
      const SizedBox(height: 4),
      Text(title, style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF141922))),
      if (small != null) Text(small, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: Color(0xFF556070))),
      if (retry) ...[const SizedBox(height: 6), FilledButton(onPressed: _load, child: const Text('Tạo mã mới'))],
    ]),
  );
}

/// Vẽ mã QR (gói `qr` chỉ tính ô, không có widget).
class QrPainter extends CustomPainter {
  QrPainter(this.data) : _img = QrImage(QrCode(payload: QrPayload.fromString(data)));
  final String data;
  final QrImage _img;
  @override
  void paint(Canvas canvas, Size size) {
    final n = _img.moduleCount;
    final cell = size.shortestSide / n;
    final p = Paint()..color = Colors.black;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (_img.isDark(y, x)) canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell + .3, cell + .3), p);
      }
    }
  }

  @override
  bool shouldRepaint(QrPainter old) => old.data != data;
}
