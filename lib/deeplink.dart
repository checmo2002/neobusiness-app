import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'store.dart';
import 'ui/login.dart';
import 'ui/personal.dart';

/// Điều hướng chung của app: hộp thoại mở từ link (mời, đặt lại mật khẩu, đăng nhập QR) dùng ngữ cảnh này.
final navKey = GlobalKey<NavigatorState>();

/// Link cho trang đăng nhập khi chưa đăng nhập: ('join'|'reset'|'ql', mã). LoginScreen nghe và mở đúng màn.
final linkRequest = ValueNotifier<(String, String)?>(null);

/// Lấy (loại, mã) từ link hệ điều hành chuyển cho app:
/// `https://bexbusiness.xyz/join/<mã>`, `/reset/<mã>`, `/ql/<mã>` hoặc `neobusiness://join/<mã>` (cả `neobusiness:///join/<mã>`).
(String, String)? parseDeepLink(Uri u) {
  if (!const ['https', 'http', 'neobusiness'].contains(u.scheme)) return null;
  final segs = [if (u.scheme == 'neobusiness' && u.host.isNotEmpty) u.host, ...u.pathSegments.where((x) => x.isNotEmpty)];
  if (segs.length != 2 || !const ['join', 'reset', 'ql'].contains(segs[0])) return null;
  if (!RegExp(r'^[A-Za-z0-9_-]{6,}$').hasMatch(segs[1])) return null;
  return (segs[0], segs[1]);
}

/// Nhận link từ hệ điều hành (lúc mở app và khi app đang chạy) rồi đưa tới đúng chỗ:
/// chưa đăng nhập → trang đăng nhập (đặt lại mật khẩu / nhớ mã mời); đã đăng nhập → hỏi tham gia / xác nhận đăng nhập QR;
/// link đặt lại mật khẩu khi đã đăng nhập → mở màn đặt mật khẩu đè lên app (như web).
class DeepLinks {
  DeepLinks(this.store, {GlobalKey<NavigatorState>? nav}) : nav = nav ?? navKey;
  final Store store;
  final GlobalKey<NavigatorState> nav;
  StreamSubscription<Uri>? _sub;
  (String, String)? _held; // link đến lúc app chưa biết đã đăng nhập hay chưa
  String? pendingQl; // mã QR nhận lúc chưa đăng nhập: đăng nhập xong thì hỏi xác nhận (bex_ql của web)
  bool _busy = false;

  void start(Stream<Uri> links) {
    _sub = links.listen(handle, onError: (_) {});
    store.addListener(_flush);
  }

  void dispose() {
    _sub?.cancel();
    store.removeListener(_flush);
  }

  bool get _signedIn => store.phase == Phase.ready || store.phase == Phase.noCompany;

  Future<void> handle(Uri u) async {
    final l = parseDeepLink(u);
    if (l == null) return;
    if (store.phase == Phase.loading) {
      _held = l;
      return;
    }
    await route(l);
  }

  Future<void> route((String, String) l) async {
    final (kind, code) = l;
    if (!_signedIn) {
      if (kind == 'ql') pendingQl = code;
      linkRequest.value = l;
      return;
    }
    final ctx = nav.currentContext;
    if (ctx == null) {
      _held = l;
      return;
    }
    switch (kind) {
      case 'reset':
        await nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => ResetPage(store, code)));
      case 'ql':
        await approveQrLogin(ctx, store, code);
      default:
        await askJoin(ctx, store, code);
    }
  }

  // Sau mỗi lần trạng thái đổi: xử lý link đang giữ, mã QR / mã mời nhận lúc chưa đăng nhập.
  Future<void> _flush() async {
    if (_busy || store.phase == Phase.loading) return;
    _busy = true;
    try {
      final h = _held;
      if (h != null) {
        _held = null;
        await route(h);
      }
      if (!_signedIn) return;
      final ql = pendingQl;
      var ctx = nav.currentContext;
      if (ql != null && ctx != null && ctx.mounted) {
        pendingQl = null;
        await approveQrLogin(ctx, store, ql);
      }
      // trang cá nhân (chưa có công ty) tự hỏi mã mời; đã có công ty thì hỏi ở đây (như start() của web)
      final join = store.pendingJoin;
      ctx = nav.currentContext;
      if (join != null && store.phase == Phase.ready && ctx != null && ctx.mounted) await askJoin(ctx, store, join);
    } finally {
      _busy = false;
    }
  }
}
