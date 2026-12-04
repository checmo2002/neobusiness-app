// Chạy với máy chủ thử (bản sao dữ liệu mẫu, root@neo.test đã đặt mật khẩu matkhau123, bật featPlans):
// NEO_SERVER=http://127.0.0.1:4009 flutter test test/settings_live_test.dart
// Tài khoản mẫu (mật khẩu matkhau123): huy (quản trị công ty), root (chủ nền tảng, không thuộc công ty nào).
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neobusiness/api.dart';
import 'package:neobusiness/notify.dart';
import 'package:neobusiness/store.dart';
import 'package:neobusiness/theme.dart';
import 'package:neobusiness/ui/plan.dart';
import 'package:neobusiness/ui/platform.dart';
import 'package:neobusiness/ui/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SilentNotifier extends Notifier {
  @override
  Future<void> init() async {}
  @override
  Future<void> show(String title, String body, String key) async {}
}

const pw = 'matkhau123';

Future<Store> signIn(SharedPreferences prefs, String email, [String pass = pw]) async {
  await prefs.remove('session'); // mỗi Store giữ phiên riêng trong bộ nhớ
  final s = Store(Api(prefs), notifier: _SilentNotifier());
  await s.login(email, pass);
  expect(s.phase, anyOf(Phase.ready, Phase.noCompany), reason: 'đăng nhập $email');
  if (s.phase == Phase.ready) await until(() => s.live, '$email nối WebSocket'); // đóng Store trước lúc nối xong thì Store báo lỗi
  return s;
}

Future<void> until(bool Function() ok, String what) async {
  for (var i = 0; i < 60 && !ok(); i++) {
    await Future.delayed(const Duration(milliseconds: 100));
  }
  expect(ok(), isTrue, reason: what);
}

// ---- TOTP (RFC 6238: HMAC-SHA1, 30 giây, 6 số) viết tay, để thử bật / tắt xác thực 2 lớp như ứng dụng xác thực

int _rotl(int x, int n) => ((x << n) | (x >> (32 - n))) & 0xFFFFFFFF;

Uint8List sha1(List<int> msg) {
  final ml = msg.length * 8;
  final b = BytesBuilder()
    ..add(msg)
    ..addByte(0x80);
  while ((b.length % 64) != 56) {
    b.addByte(0);
  }
  b.add((ByteData(8)..setUint64(0, ml)).buffer.asUint8List());
  final m = b.toBytes();
  var h = [0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0];
  for (var off = 0; off < m.length; off += 64) {
    final w = List<int>.filled(80, 0);
    for (var i = 0; i < 16; i++) {
      w[i] = ByteData.sublistView(m, off + i * 4, off + i * 4 + 4).getUint32(0);
    }
    for (var i = 16; i < 80; i++) {
      w[i] = _rotl(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
    }
    var [a, bb, c, d, e] = h;
    for (var i = 0; i < 80; i++) {
      final (f, k) = i < 20
          ? ((bb & c) | ((~bb) & d), 0x5A827999)
          : i < 40
          ? (bb ^ c ^ d, 0x6ED9EBA1)
          : i < 60
          ? ((bb & c) | (bb & d) | (c & d), 0x8F1BBCDC)
          : (bb ^ c ^ d, 0xCA62C1D6);
      final t = (_rotl(a, 5) + (f & 0xFFFFFFFF) + e + k + w[i]) & 0xFFFFFFFF;
      e = d;
      d = c;
      c = _rotl(bb, 30);
      bb = a;
      a = t;
    }
    h = [(h[0] + a) & 0xFFFFFFFF, (h[1] + bb) & 0xFFFFFFFF, (h[2] + c) & 0xFFFFFFFF, (h[3] + d) & 0xFFFFFFFF, (h[4] + e) & 0xFFFFFFFF];
  }
  final out = ByteData(20);
  for (var i = 0; i < 5; i++) {
    out.setUint32(i * 4, h[i]);
  }
  return out.buffer.asUint8List();
}

Uint8List hmacSha1(List<int> key, List<int> msg) {
  final k = Uint8List(64)..setAll(0, key.length > 64 ? sha1(key) : key);
  return sha1([...k.map((x) => x ^ 0x5c), ...sha1([...k.map((x) => x ^ 0x36), ...msg])]);
}

List<int> b32decode(String s) {
  const abc = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  var bits = 0, v = 0;
  final out = <int>[];
  for (final ch in s.toUpperCase().replaceAll(RegExp('[^A-Z2-7]'), '').split('')) {
    v = ((v << 5) | abc.indexOf(ch)) & 0xFFFF;
    bits += 5;
    if (bits >= 8) {
      out.add((v >> (bits - 8)) & 255);
      bits -= 8;
    }
  }
  return out;
}

String totp(String secret, [DateTime? at]) {
  final step = (at ?? DateTime.now()).millisecondsSinceEpoch ~/ 30000;
  final h = hmacSha1(b32decode(secret), (ByteData(8)..setUint64(0, step)).buffer.asUint8List());
  final o = h[19] & 15;
  final bin = ((h[o] & 0x7f) << 24) | (h[o + 1] << 16) | (h[o + 2] << 8) | h[o + 3];
  return (bin % 1000000).toString().padLeft(6, '0');
}

/// Bật xác thực 2 lớp như người dùng: xin mã khoá, tính mã 6 số, xác nhận. Trả về mã khoá để tắt về sau.
Future<String> enable2fa(Store s) async {
  final r = await s.api.post('/api/me/2fa/start') as Map;
  expect('${r['otpauth']}', startsWith('otpauth://totp/'));
  expect(QrView('${r['otpauth']}'), isNotNull);
  await s.api.post('/api/me/2fa/confirm', {'code': totp('${r['secret']}')});
  return '${r['secret']}';
}

void main() {
  final server = Platform.environment['NEO_SERVER'];

  test('TOTP viết tay đúng chuẩn RFC 6238 (mẫu SHA1 của RFC)', () {
    expect(sha1('abc'.codeUnits).map((b) => b.toRadixString(16).padLeft(2, '0')).join(), 'a9993e364706816aba3e25717850c26c9cd0d89d');
    // khoá "12345678901234567890" (base32 GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ), t = 59 giây -> 94287082 (8 số) -> 287082
    expect(totp('GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ', DateTime.fromMillisecondsSinceEpoch(59000)), '287082');
  });

  test(
    'Cài đặt cá nhân: hồ sơ, đổi mật khẩu, xác thực 2 lớp, Neox trên Claude, gói và thanh toán',
    () async {
      HttpOverrides.global = null;
      SharedPreferences.setMockInitialValues({'server': server!});
      final prefs = await SharedPreferences.getInstance();
      var h = await signIn(prefs, 'huy@neo.test');
      final old = (h.me['name'], h.me['about']);

      // hồ sơ: lưu tên và giới thiệu, tải lại bootstrap thấy ngay
      final about = 'Thử app ${DateTime.now().millisecondsSinceEpoch % 100000}';
      await h.api.post('/api/me/profile', {'name': 'Huy thử app', 'about': about});
      await h.loadBootstrap();
      expect(h.me['name'], 'Huy thử app');
      expect(h.me['about'], about);
      expect(h.users[h.myId]!.name, 'Huy thử app');
      await h.api.post('/api/me/profile', {'name': old.$1, 'about': old.$2, 'color': '#2FB6A3'});
      await h.loadBootstrap();
      expect(h.me['name'], old.$1);
      expect(h.me['color'], '#2FB6A3');

      // đổi mật khẩu (trường "next" như web), đăng nhập bằng mật khẩu mới, đổi lại
      await expectLater(h.api.post('/api/me/password', {'current': 'sai-mat-khau', 'next': 'matkhaumoi456'}), throwsA(isA<ApiError>()));
      await h.api.post('/api/me/password', {'current': pw, 'next': 'matkhaumoi456'});
      h.dispose();
      final h2 = await signIn(prefs, 'huy@neo.test', 'matkhaumoi456');
      expect(h2.phase, Phase.ready);
      await h2.api.post('/api/me/password', {'current': 'matkhaumoi456', 'next': pw});
      h2.dispose();
      h = await signIn(prefs, 'huy@neo.test');

      // xác thực 2 lớp: bật bằng mã tự tính, bootstrap báo đang bật, tắt bằng mã
      final secret = await enable2fa(h);
      await h.loadBootstrap();
      expect(h.me['totpEnabled'], true);
      await expectLater(h.api.post('/api/me/2fa/disable', {'code': '000000'}), throwsA(isA<ApiError>()));
      await h.api.post('/api/me/2fa/disable', {'code': totp(secret)});
      await h.loadBootstrap();
      expect(h.me['totpEnabled'], false);

      // Neox trên Claude: danh sách kết nối và địa chỉ MCP
      final ai = await h.api.get('/api/me/ai-grants') as Map;
      expect(ai['grants'], isA<List>());
      expect('${ai['mcpUrl']}', endsWith('/mcp'));

      // gói và xác minh: bật tính năng gói, quản trị viên đọc được gói, giá, thanh toán
      expect(h.features['plans'], true);
      final co = await h.api.get('/api/company') as Map;
      expect((co['plans'] as Map).keys, containsAll(['free', 'starter', 'business', 'premium']));
      expect(co['members'], greaterThan(0));
      final bill = await h.api.get('/api/billing') as Map;
      expect((bill['prices'] as Map).keys, containsAll(paidPlans));
      expect((bill['discounts'] as Map)['12'], 0.8);

      // xuất dữ liệu cá nhân
      final ex = await h.api.get('/api/me/export') as Map;
      expect((ex['profile'] as Map)['email'], 'huy@neo.test');
      h.dispose();
    },
    skip: server == null ? 'đặt NEO_SERVER để chạy' : false,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'Quản lý nền tảng: chặn khi chưa có 2 lớp, đọc / lưu cài đặt, đơn VietQR từ công ty tới chủ nền tảng',
    () async {
      HttpOverrides.global = null;
      SharedPreferences.setMockInitialValues({'server': server!});
      final prefs = await SharedPreferences.getInstance();
      final root = await signIn(prefs, 'root@neo.test');
      final adm = await root.api.get('/api/platform/admins') as Map; // không cần 2 lớp
      expect((adm['admins'] as List).any((a) => a['email'] == 'root@neo.test'), true);
      try {
        await root.api.get('/api/platform/companies');
        fail('phải bị chặn khi chưa bật 2 lớp');
      } on ApiError catch (e) {
        expect(e.message, contains('2 lớp'));
      }
      final secret = await enable2fa(root);
      try {
        final b = await root.api.get('/api/platform/billing') as Map;
        final st = b['settings'] as Map;
        expect(st['features'], isA<Map>());
        expect(st['turn'], isA<Map>());
        expect((b['banks'] as Map).containsKey('970436'), true);
        expect(((await root.api.get('/api/platform/companies')) as Map)['companies'], isNotEmpty);
        expect(((await root.api.get('/api/platform/stats')) as Map)['days'], hasLength(30));

        // lưu một trường vô hại + tài khoản nhận tiền
        final site = 'https://thu-app-${DateTime.now().millisecondsSinceEpoch % 1000}.example.vn';
        await root.api.post('/api/platform/settings', {
          'siteUrl': site,
          'bank': {'bin': '970436', 'account': '0123456789', 'name': 'cong ty thu'},
        });
        final st2 = ((await root.api.get('/api/platform/billing')) as Map)['settings'] as Map;
        expect(st2['siteUrl'], site);
        expect((st2['bank'] as Map)['name'], 'CONG TY THU');

        // công ty tạo đơn VietQR, chủ nền tảng thấy đơn chờ rồi bấm "Chưa nhận"
        final h = await signIn(prefs, 'huy@neo.test');
        final o = ((await h.api.post('/api/billing/orders', {'plan': 'starter', 'months': 3})) as Map)['order'] as Map;
        expect('${o['qr']}', startsWith('000201'));
        expect(QrView('${o['qr']}'), isNotNull);
        final pend = (((await root.api.get('/api/platform/billing')) as Map)['orders'] as List).cast<Map>().where((x) => x['status'] == 'pending');
        expect(pend.any((x) => x['id'] == o['id']), true);
        await root.api.post('/api/platform/billing/orders/${o['id']}/reject', {});
        final mine = (((await h.api.get('/api/billing')) as Map)['orders'] as List).cast<Map>().firstWhere((x) => x['id'] == o['id']);
        expect(mine['status'], 'cancelled');
        h.dispose();
      } finally {
        await root.api.post('/api/me/2fa/disable', {'code': totp(secret)});
        root.dispose();
      }
    },
    skip: server == null ? 'đặt NEO_SERVER để chạy' : false,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  // Dựng giao diện thật ở cỡ máy tính và điện thoại: mọi thẻ Cài đặt, Gói, Nền tảng; không lỗi bố cục, không tràn.
  testWidgets(
    'giao diện Cài đặt, Gói, Nền tảng: máy tính và điện thoại',
    (tester) async {
      HttpOverrides.global = null;
      SharedPreferences.setMockInitialValues({'server': server!});
      final prefs = await SharedPreferences.getInstance();
      final h = (await tester.runAsync(() => signIn(prefs, 'huy@neo.test')))!;
      final root = (await tester.runAsync(() => signIn(prefs, 'root@neo.test')))!;
      Future<void> settle() async {
        for (var i = 0; i < 8; i++) {
          await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      void noError(String what) {
        var ex = tester.takeException();
        if (ex is MissingPluginException) ex = null; // máy kiểm thử không có WebRTC (thẻ Giọng nói và video); app thật có

        if (ex != null) debugPrint('XX $what ${ex is FlutterError ? ex.diagnostics.map((d) => d.toStringDeep()).join('\n') : ex}');
        expect(ex, isNull, reason: what);
      }

      Future<void> show(Widget w) async {
        await tester.pumpWidget(MaterialApp(theme: buildTheme(Brightness.dark), home: Scaffold(body: w)));
        await settle();
      }

      for (final size in [const Size(1400, 900), const Size(390, 844)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;

        await show(SettingsPage(h, key: UniqueKey()));
        expect(find.text('Cài đặt người dùng'), findsOneWidget);
        expect(find.text('Lưu hồ sơ'), findsOneWidget);
        for (final (_, label, _) in settingsTabs) {
          await tester.tap(find.text(label).first);
          await settle();
          noError('$size $label');
        }
        expect(find.text('Dữ liệu của tôi'), findsOneWidget);
        await tester.tap(find.text('Bảo mật').first);
        await settle();
        await tester.tap(find.text('Bật xác thực 2 lớp'));
        await settle();
        expect(find.byType(QrView), findsOneWidget, reason: 'hiện mã QR để quét');
        expect(find.text('Xác nhận và bật'), findsOneWidget);
        noError('$size QR 2 lớp');
        await tester.tap(find.text('Neox trên Claude').first);
        await settle();
        expect(find.text('Dùng Neox từ Claude'), findsOneWidget);

        await show(PlanPage(h, key: UniqueKey()));
        expect(find.text('Gói hiện tại'), findsWidgets);
        expect(find.text('Bốn loại tích xác minh'), findsOneWidget);
        noError('$size Gói');

        // chưa bật 2 lớp: chỉ có lời nhắc
        await show(PlatformPage(root, key: UniqueKey()));
        expect(find.text('Bật xác thực 2 lớp trước'), findsOneWidget);
        noError('$size Nền tảng chưa 2 lớp');
      }
      // có 2 lớp: đủ trang nền tảng
      final secret = (await tester.runAsync(() => enable2fa(root)))!;
      try {
        for (final size in [const Size(1400, 900), const Size(390, 844)]) {
          tester.view.physicalSize = size;
          await show(PlatformPage(root, key: UniqueKey()));
          expect(find.text('Cài đặt nền tảng'), findsOneWidget);
          expect(find.text('Tổng quan nền tảng'), findsOneWidget);
          await tester.scrollUntilVisible(find.text('Lưu cài đặt'), 400, scrollable: find.byType(Scrollable).first);
          await settle();
          noError('$size Nền tảng');
        }
      } finally {
        await tester.runAsync(() => root.api.post('/api/me/2fa/disable', {'code': totp(secret)}));
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 30)); // hết hẹn giờ thông báo nhỏ và giữ kết nối HTTP
      h.dispose();
      root.dispose();
      tester.view.reset();
    },
    skip: server == null,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
