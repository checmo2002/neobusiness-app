// Chạy với máy chủ thử (bản sao dữ liệu riêng):
// NEO_SERVER=http://127.0.0.1:4010 flutter test test/auth_live_test.dart
// Cần huy@neo.test (quản trị, mật khẩu matkhau123) và phamanhtuan@neo.test (tài khoản do công ty cấp). Cần lệnh `node` để tính mã 2 lớp.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neobusiness/theme.dart';
import 'package:neobusiness/ui/personal.dart';
import 'package:neobusiness/api.dart';
import 'package:neobusiness/notify.dart';
import 'package:neobusiness/store.dart';
import 'package:neobusiness/ui/login.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SilentNotifier extends Notifier {
  @override
  Future<void> init() async {}
  @override
  Future<void> show(String title, String body, String key) async {}
}

/// Mã TOTP giống totp() của máy chủ (HMAC-SHA1, 30 giây, 6 số).
Future<String> totp(String secret) async {
  const js = r'''const [s]=process.argv.slice(1);const B='ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';let bits=0,v=0;const out=[];
for(const ch of s){v=(v<<5)|B.indexOf(ch);bits+=5;if(bits>=8){out.push((v>>>(bits-8))&255);bits-=8;}}
const b=Buffer.alloc(8);b.writeBigUInt64BE(BigInt(Math.floor(Date.now()/30000)));
const h=require('crypto').createHmac('sha1',Buffer.from(out)).update(b).digest();const o=h[h.length-1]&15;
process.stdout.write(((h.readUInt32BE(o)&0x7fffffff)%1000000).toString().padStart(6,'0'));''';
  final r = await Process.run('node', ['-e', js, secret]);
  return '${r.stdout}';
}

Future<void> until(bool Function() ok, String what) async {
  for (var i = 0; i < 60 && !ok(); i++) {
    await Future.delayed(const Duration(milliseconds: 100));
  }
  expect(ok(), isTrue, reason: what);
}

void main() {
  final server = Platform.environment['NEO_SERVER'];
  late SharedPreferences prefs;

  /// Mỗi người một Store; xoá phiên đang lưu trong SharedPreferences dùng chung trước khi tạo.
  Future<Store> fresh() async {
    await prefs.remove('session');
    return Store(Api(prefs), notifier: _SilentNotifier());
  }

  // vẽ thử các màn ở cỡ điện thoại và máy tính: không tràn, không lỗi (không có máy chủ: mọi lệnh mạng báo lỗi)
  for (final size in [const Size(360, 740), const Size(1280, 800)]) {
    testWidgets('các màn đăng nhập + trang cá nhân vẽ được ở ${size.width.toInt()}px', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      SharedPreferences.setMockInitialValues({'server': 'http://127.0.0.1:9'});
      final s = Store(Api(await SharedPreferences.getInstance()), notifier: _SilentNotifier());
      Widget app(Widget w) => MaterialApp(theme: buildTheme(Brightness.dark), home: w);
      for (final p in [Phase.signedOut, Phase.needOtp, Phase.mustChange, Phase.setup]) {
        s.phase = p;
        await t.pumpWidget(app(LoginScreen(s, key: ValueKey(p))));
        await t.pump(const Duration(milliseconds: 50));
      }
      s.phase = Phase.signedOut;
      s.state = {'signupBusiness': true};
      await t.pumpWidget(app(LoginScreen(s, key: const ValueKey('su'))));
      await t.tap(find.text('Tạo tài khoản (cá nhân hoặc doanh nghiệp)'));
      await t.pump();
      await t.tap(find.text('Doanh nghiệp'));
      await t.pump();
      expect(find.text('Tạo tài khoản và công ty'), findsOneWidget);
      s.me = {'id': 1, 'name': 'Lan', 'email': 'lan@x.vn'};
      s.features = {'jobs': true, 'plans': true};
      s.phase = Phase.noCompany;
      await t.pumpWidget(app(PersonalShell(s)));
      await t.pump(const Duration(milliseconds: 50));
      expect(find.text('Chào Lan!'), findsOneWidget);
      expect(find.text('Lập công ty của bạn'), findsOneWidget);
      for (final tab in ['Gói cá nhân', 'Tài khoản']) {
        await t.tap(find.text(tab).last);
        await t.pump(const Duration(milliseconds: 50));
      }
      s.me = {'id': 1, 'name': 'Quản trị', 'email': 'root@x.vn', 'isPlatformAdmin': true};
      await t.pumpWidget(app(PersonalShell(s, key: const ValueKey('plat'))));
      await t.pump(const Duration(milliseconds: 50));
      expect(find.text('Quản lý nền tảng'), findsWidgets);
      await t.pumpWidget(const SizedBox()); // dừng bộ hẹn giờ của trang cá nhân
    });
  }

  test('parseLink nhận link / mã mời, đặt lại mật khẩu, đăng nhập QR', () {
    expect(parseLink('https://bexbusiness.xyz/join/Ab3dE9xy'), ('join', 'Ab3dE9xy'));
    expect(parseLink(' Ab3dE9xy '), ('join', 'Ab3dE9xy'));
    expect(parseLink('http://x/reset/${'a' * 43}'), ('reset', 'a' * 43));
    expect(parseLink('a' * 43), ('reset', 'a' * 43));
    expect(parseLink('https://x/ql/abcdefghijklmnop'), ('ql', 'abcdefghijklmnop'));
    expect(parseLink('xin chào'), isNull);
    expect(QrPainter('https://bexbusiness.xyz/ql/abcdefghijklmnop').shouldRepaint(QrPainter('khác')), isTrue);
  });

  test('đăng nhập sai, đăng ký cá nhân, link mời, duyệt, quên mật khẩu, mật khẩu tạm, 2 lớp, đăng nhập QR', () async {
    HttpOverrides.global = null; // bài vẽ thử (testWidgets) chặn mạng cho cả tệp; bài này cần máy chủ thật
    SharedPreferences.setMockInitialValues({'server': server!});
    prefs = await SharedPreferences.getInstance();
    await prefs.setString('server', server); // getInstance() giữ bản cũ của bài vẽ thử ở trên

    // trạng thái máy chủ đọc được trước khi đăng nhập
    final x = await fresh();
    await x.start();
    expect(x.phase, Phase.signedOut);
    expect(x.state['platformReady'], isTrue);

    // sai mật khẩu
    await expectLater(x.login('huy@neo.test', 'sai-mat-khau'), throwsA(isA<ApiError>().having((e) => e.message, 'message', 'Email hoặc mật khẩu không đúng')));
    expect(x.phase, Phase.signedOut);

    // quản trị
    final a = await fresh();
    await a.login('huy@neo.test', 'matkhau123');
    expect(a.phase, Phase.ready);

    // đăng ký cá nhân -> trang cá nhân
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final email = 'canhan$stamp@neo.test';
    final u = await fresh();
    await u.api.post('/api/signup', {'accountType': 'personal', 'name': 'Cá Nhân Thử', 'email': email, 'password': 'matkhau123'});
    await u.refresh();
    expect(u.phase, Phase.noCompany);
    expect(u.me['email'], email);

    // quản trị tạo link mời; người mới xem trước, gửi yêu cầu, huỷ, gửi lại
    final inv = (await a.api.post('/api/hr/invites', {'label': 'Thử app $stamp'}) as Map)['invite'] as Map;
    final code = inv['code'] as String;
    final preview = await (await fresh()).api.get('/api/join/$code') as Map; // xem trước không cần đăng nhập
    expect(preview['active'], isTrue);
    expect((preview['company'] as Map)['id'], a.company['id']);
    final r1 = (await u.api.post('/api/join/$code', {'note': 'em xin vào'}) as Map)['request'] as Map;
    expect(r1['status'], 'pending');
    await u.api.post('/api/me/joins/${r1['id']}/cancel');
    var mine = ((await u.api.get('/api/me/joins') as Map)['requests'] as List).cast<Map>();
    expect(mine.firstWhere((r) => r['id'] == r1['id'])['status'], 'cancelled');
    final r2 = (await u.api.post('/api/join/$code', {'note': 'em xin vào lại'}) as Map)['request'] as Map;
    mine = ((await u.api.get('/api/me/joins') as Map)['requests'] as List).cast<Map>();
    expect(mine.first['status'], 'pending');

    // Nhân sự duyệt -> người mới vào công ty
    final pending = ((await a.api.get('/api/hr/joins') as Map)['pending'] as List).cast<Map>();
    expect(pending.any((p) => p['id'] == r2['id']), isTrue, reason: 'yêu cầu hiện ở Chờ duyệt');
    final dept = a.departments.firstWhere((d) => d['kind'] != 'leadership');
    await a.api.post('/api/hr/joins/${r2['id']}/approve', {'deptId': dept['id'], 'position': 'nhan_vien'});
    await u.refresh();
    expect(u.phase, Phase.ready);
    expect(u.company['id'], a.company['id']);

    // quên mật khẩu: máy chủ thử chưa cài email -> mail=false
    final fg = await u.api.post('/api/forgot', {'email': email}) as Map;
    expect(fg['ok'], isTrue);
    expect(fg.containsKey('mail'), isTrue);
    expect((await u.api.get('/api/reset/${'z' * 43}') as Map)['valid'], isFalse);

    // 2 lớp: bật cho người mới, đăng nhập lại phải qua bước mã
    final secret = (await u.api.post('/api/me/2fa/start') as Map)['secret'] as String;
    await u.api.post('/api/me/2fa/confirm', {'code': await totp(secret)});
    await until(() => u.live, 'u nối WebSocket'); // đóng khi WebSocket còn đang nối thì Store báo lỗi sau dispose
    u.dispose();
    final o = await fresh();
    await o.login(email, 'matkhau123');
    expect(o.phase, Phase.needOtp);
    await expectLater(o.otp('000000'), throwsA(isA<ApiError>()));
    await o.otp(await totp(secret));
    expect(o.phase, Phase.ready);
    await until(() => o.live, 'o nối WebSocket'); // đóng khi WebSocket còn đang nối thì Store báo lỗi sau dispose
    o.dispose();

    // mật khẩu tạm: quản trị cấp lại -> đăng nhập phải đổi mật khẩu trước
    final users = ((await a.api.get('/api/admin/users') as Map)['users'] as List).cast<Map>();
    final tuan = users.firstWhere((x) => x['email'] == 'phamanhtuan@neo.test');
    final temp = (await a.api.post('/api/admin/users/${tuan['id']}/reset') as Map)['tempPassword'] as String;
    final m = await fresh();
    await m.login('phamanhtuan@neo.test', temp);
    expect(m.phase, Phase.mustChange);
    await expectLater(m.api.post('/api/me/password', {'current': 'sai', 'next': 'matkhau123'}), throwsA(isA<ApiError>()));
    await m.api.post('/api/me/password', {'current': temp, 'next': 'matkhau123'});
    await m.refresh();
    expect(m.phase, Phase.ready);
    await until(() => m.live, 'm nối WebSocket'); // đóng khi WebSocket còn đang nối thì Store báo lỗi sau dispose
    m.dispose();

    // đăng nhập bằng mã QR: máy mới tạo mã, quản trị (đã đăng nhập) đồng ý, máy mới vào được
    final d = await fresh();
    final q = await d.api.post('/api/qrlogin') as Map;
    expect((await d.api.get('/api/qrlogin/${q['id']}?s=${q['secret']}') as Map)['status'], 'pending');
    final info = await a.api.get('/api/qrlogin/${q['id']}/info') as Map;
    expect(info['device'], isNotEmpty);
    expect((await d.api.get('/api/qrlogin/${q['id']}?s=${q['secret']}') as Map)['scanned'], isTrue);
    await a.api.post('/api/qrlogin/${q['id']}/approve', {'approve': true});
    expect((await d.api.get('/api/qrlogin/${q['id']}?s=${q['secret']}') as Map)['status'], 'approved');
    await d.refresh();
    expect(d.phase, Phase.ready);
    expect(d.me['email'], 'huy@neo.test');
    await until(() => d.live, 'd nối WebSocket'); // đóng khi WebSocket còn đang nối thì Store báo lỗi sau dispose
    d.dispose();

    await a.logout();
    expect(a.phase, Phase.signedOut);
  }, skip: server == null ? 'đặt NEO_SERVER để chạy' : false, timeout: const Timeout(Duration(minutes: 2)));
}
