// NEO_SERVER=http://127.0.0.1:4020 flutter test test/golden/acct_parity_test.dart [--name …] → build/shots/acct-app-*.png
// So với build/shots/acct-web-*.png (tool/web_shot_auth.mjs cho trang chưa đăng nhập, tool/web_shot.mjs cho trang trong app).
@Tags(['parity']) // cần máy chủ thử (NEO_SERVER); CI bỏ qua bằng --exclude-tags parity
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neobusiness/api.dart';
import 'package:neobusiness/store.dart';
import 'package:neobusiness/theme.dart';
import 'package:neobusiness/update.dart';
import 'package:neobusiness/ui/home.dart';
import 'package:neobusiness/ui/login.dart';
import 'package:neobusiness/ui/personal.dart';
import 'package:neobusiness/ui/platform.dart';
import 'package:neobusiness/ui/voice.dart';
import 'package:neobusiness/voice.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'shot.dart';

Finder vScroll() => find.descendant(of: find.byType(PlatformPage), matching: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down)).first;

const sizes = {'': Size(1400, 900), '-390': Size(390, 844)};

Future<Store> signedOut(WidgetTester t, String theme) async {
  HttpOverrides.global = null;
  SharedPreferences.setMockInitialValues({'server': server, 'theme': theme});
  final p = await SharedPreferences.getInstance();
  final s = Store(Api(p), notifier: SilentNotifier());
  await t.runAsync(s.refresh);
  return s;
}

Future<void> pumpApp(WidgetTester t, Store s, String theme, Size size, Widget Function() home, {bool banner = false}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  await t.pumpWidget(ListenableBuilder(
    listenable: s,
    builder: (_, _) => MaterialApp(debugShowCheckedModeBanner: false, builder: banner ? (c, child) => UpdateBanner(child: child!) : null, theme: buildTheme(theme == 'dark' ? Brightness.dark : Brightness.light), home: home()),
  ));
  await settle(t);
}

Future<void> done(WidgetTester t, Store s) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(minutes: 5));
  s.dispose();
}

/// Mã TOTP (như totp() của máy chủ). root@neo.test trên máy chủ thử của mục này có bí mật JBSWY3DPEHPK3PXP
/// (đặt bằng node:sqlite trên bản sao dữ liệu riêng, xem báo cáo).
Future<String> totp(String secret) async {
  const js = r'''const [s]=process.argv.slice(1);const B='ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';let bits=0,v=0;const out=[];
for(const ch of s){v=(v<<5)|B.indexOf(ch);bits+=5;if(bits>=8){out.push((v>>>(bits-8))&255);bits-=8;}}
const b=Buffer.alloc(8);b.writeBigUInt64BE(BigInt(Math.floor(Date.now()/30000)));
const h=require('crypto').createHmac('sha1',Buffer.from(out)).update(b).digest();const o=h[h.length-1]&15;
process.stdout.write(((h.readUInt32BE(o)&0x7fffffff)%1000000).toString().padStart(6,'0'));''';
  return '${(await Process.run('node', ['-e', js, secret])).stdout}';
}

/// Đăng nhập rồi vẽ app như main.dart (PersonalShell hoặc HomeScreen); [go] chọn mục.
Future<void> inApp(WidgetTester t, String email, String th, String sz, Future<void> Function(Store s) body, {String? go, bool banner = false}) async {
  await loadFonts();
  final Store s;
  if (email == 'root@neo.test') {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'server': server, 'theme': th});
    s = Store(Api(await SharedPreferences.getInstance()), notifier: SilentNotifier());
    await t.runAsync(() async {
      await s.login(email, 'matkhau123');
      await s.otp(await totp('JBSWY3DPEHPK3PXP'));
    });
  } else {
    s = await signIn(t, email, prefs: {'theme': th});
  }
  final v = Voice(s);
  if (go != null) s.go(go);
  await pumpApp(t, s, th, sizes[sz]!, () => s.phase == Phase.noCompany ? PersonalShell(s) : VoiceToasts(v, child: HomeScreen(s, v)), banner: banner);
  await settle(t);
  await body(s);
  await done(t, s);
  v.dispose();
}

void main() {
  for (final th in ['dark', 'light']) {
    for (final sz in sizes.keys) {
      testWidgets('personal $th$sz', (t) => inApp(t, 'lan@neo.test', th, sz, (s) async {
        await shot(t, 'acct-app-pstart-$th$sz');
        if (sz.isEmpty) {
          await t.tap(find.text('Gói cá nhân').first);
          await settle(t);
          await shot(t, 'acct-app-pplan-$th');
        }
      }));
      testWidgets('settings $th$sz', (t) => inApp(t, 'huy@neo.test', th, sz, go: 'settings', (s) async {
        const tabs = {'profile': 'Hồ sơ', 'voice': 'Giọng nói và video', 'look': 'Giao diện và thông báo', 'security': 'Bảo mật', 'ai': 'Neox trên Claude', 'privacy': 'Quyền riêng tư'};
        for (final e in tabs.entries) {
          if (th == 'light' && e.key != 'profile' && e.key != 'security') continue;
          if (e.key != 'profile') {
            await t.tap(find.text(e.value).first);
            await settle(t, 6);
            t.takeException(); // flutter_webrtc không có trong bài thử
          }
          await shot(t, 'acct-app-set-${e.key}-$th$sz');
        }
      }));
      testWidgets('platform $th$sz', (t) => inApp(t, 'root@neo.test', th, sz, (s) async {
        await shot(t, 'acct-app-platform-$th$sz');
        if (sz.isEmpty) {
          await t.drag(vScroll(), const Offset(0, -800));
          await settle(t, 3);
          await shot(t, 'acct-app-platform2-$th');
          await t.drag(vScroll(), const Offset(0, -900));
          await settle(t, 3);
          await shot(t, 'acct-app-platform3-$th');
        }
      }));
      testWidgets('banner toast $th$sz', (t) => inApp(t, 'huy@neo.test', th, sz, go: 'settings', banner: true, (s) async {
        updater.version = '1.5.0';
        // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
        updater.notifyListeners();
        s.toast('Đã lưu hồ sơ');
        await settle(t, 4);
        await shot(t, 'acct-app-vnote-$th$sz');
        updater.version = null;
      }));
      testWidgets('plan $th$sz', (t) => inApp(t, 'huy@neo.test', th, sz, go: 'plan', (s) async {
        await shot(t, 'acct-app-plan-$th$sz');
      }));
    }
  }

  for (final th in ['dark', 'light']) {
    for (final e in sizes.entries) {
      testWidgets('auth $th${e.key}', (t) async {
        await loadFonts();
        final s = await signedOut(t, th);
        await pumpApp(t, s, th, e.value, () => LoginScreen(s));
        await settle(t, 6);
        await shot(t, 'acct-app-login-$th${e.key}');
        await t.tap(find.text('Quên mật khẩu?'));
        await settle(t, 3);
        await shot(t, 'acct-app-forgot-$th${e.key}');
        await t.tap(find.text('← Quay lại đăng nhập'));
        await settle(t, 3);
        await t.tap(find.textContaining('Tạo tài khoản (cá nhân'));
        await settle(t, 4);
        await shot(t, 'acct-app-signup-$th${e.key}');
        await t.tap(find.text('Doanh nghiệp'));
        await settle(t, 2);
        await shot(t, 'acct-app-signupbiz-$th${e.key}');
        s.phase = Phase.needOtp;
        s.go(s.section);
        await settle(t, 4);
        await shot(t, 'acct-app-otp-$th${e.key}');
        s.phase = Phase.mustChange;
        s.go(s.section);
        await settle(t, 2);
        await shot(t, 'acct-app-mustchange-$th${e.key}');
        await done(t, s);
      });
    }
  }
}
