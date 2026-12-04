import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart';

/// Đăng nhập (và bước mã xác thực 2 lớp). Đăng ký / tham gia công ty vẫn làm trên web ở bước này.
class LoginScreen extends StatefulWidget {
  const LoginScreen(this.store, {super.key});
  final Store store;
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _pw = TextEditingController();
  final _code = TextEditingController();
  late final _server = TextEditingController(text: widget.store.api.baseUrl);
  bool _busy = false;
  bool _showServer = false;
  String? _err;

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _err = null;
    });
    final s = widget.store;
    try {
      if (s.phase == Phase.needOtp) {
        await s.otp(_code.text);
      } else {
        if (_server.text.trim() != s.api.baseUrl) await s.api.setServer(_server.text.isEmpty ? Api.defaultServer : _server.text);
        await s.login(_email.text, _pw.text);
      }
    } on ApiError catch (e) {
      _err = e.message;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final otp = widget.store.phase == Phase.needOtp;
    final noCo = widget.store.phase == Phase.noCompany;
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: ClipRRect(borderRadius: BorderRadius.circular(18), child: Image.asset('assets/icon.png', width: 72, height: 72)),
                  ),
                  const SizedBox(height: 16),
                  const Center(child: Wordmark(size: 28)),
                  const SizedBox(height: 6),
                  Center(
                    child: Text(otp ? 'Nhập mã 6 số trong ứng dụng xác thực' : 'Đăng nhập để vào công ty của bạn', style: TextStyle(color: n.mut)),
                  ),
                  const SizedBox(height: 28),
                  if (noCo) ...[
                    Text('Tài khoản này chưa thuộc công ty nào. Mở link mời của công ty trên trình duyệt để tham gia, rồi đăng nhập lại.', style: TextStyle(color: n.mut)),
                    const SizedBox(height: 16),
                    FilledButton(onPressed: widget.store.logout, child: const Text('Đăng xuất')),
                  ] else if (otp) ...[
                    TextField(
                      controller: _code,
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 22, letterSpacing: 8),
                      decoration: const InputDecoration(counterText: '', hintText: '000000'),
                      onSubmitted: (_) => _go(),
                      autofillHints: const [AutofillHints.oneTimeCode],
                    ),
                  ] else ...[
                    TextField(
                      controller: _email,
                      autofocus: true,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'Email'),
                      autofillHints: const [AutofillHints.email],
                      textInputAction: TextInputAction.next,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _pw,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: 'Mật khẩu'),
                      autofillHints: const [AutofillHints.password],
                      onSubmitted: (_) => _go(),
                    ),
                    if (_showServer) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: _server,
                        keyboardType: TextInputType.url,
                        decoration: const InputDecoration(labelText: 'Máy chủ', helperText: 'Để trống để dùng bexbusiness.xyz'),
                      ),
                    ],
                  ],
                  if (_err != null) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Icon(Icons.error_outline, size: 18, color: n.bad),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(_err!, style: TextStyle(color: n.bad)),
                        ),
                      ],
                    ),
                  ],
                  if (!noCo) ...[
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: _busy ? null : _go,
                      child: _busy ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : Text(otp ? 'Xác nhận' : 'Đăng nhập'),
                    ),
                  ],
                  if (!otp && !noCo)
                    TextButton(
                      onPressed: () => setState(() => _showServer = !_showServer),
                      child: Text(_showServer ? 'Ẩn máy chủ' : 'Máy chủ khác', style: TextStyle(color: n.mut)),
                    ),
                  if (otp)
                    TextButton(
                      onPressed: widget.store.logout,
                      child: Text('Quay lại', style: TextStyle(color: n.mut)),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
