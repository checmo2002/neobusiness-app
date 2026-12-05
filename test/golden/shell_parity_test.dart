// Khung app (thanh tiêu đề, cột trái, cột kênh, thẻ cá nhân, thành viên, thanh dưới điện thoại) so với web.
// NEO_SERVER=http://127.0.0.1:4016 flutter test test/golden/shell_parity_test.dart → build/shots/shell-app-*.png
@Tags(['parity']) // cần máy chủ thử (NEO_SERVER); CI bỏ qua bằng --exclude-tags parity
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neobusiness/theme.dart';
import 'package:neobusiness/ui/home.dart';
import 'package:neobusiness/ui/titlebar.dart';
import 'package:neobusiness/ui/voice.dart';
import 'package:neobusiness/voice.dart';

import 'shot.dart';

void main() {
  testWidgets('thanh tiêu đề', (t) async {
    await loadFonts();
    t.view.physicalSize = const Size(700, 80);
    t.view.devicePixelRatio = 1;
    for (final b in Brightness.values) {
      await t.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(b),
        home: const TitleBar(title: '(3) NeoBusiness', show: true, child: Scaffold()),
      ));
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      await t.pump();
      await shot(t, 'shell-app-titlebar-${b.name}');
    }
    t.view.reset();
  });
  for (final theme in ['dark', 'light']) {
    testWidgets('khung app $theme', (t) async {
      await loadFonts();
      final s = await signIn(t, 'huy@neo.test', prefs: {'theme': theme});
      final v = Voice(s);
      Future<void> size(double w, double h) async {
        t.view.physicalSize = Size(w, h);
        t.view.devicePixelRatio = 1;
        await settle(t, 4);
      }

      await t.pumpWidget(ListenableBuilder(
        listenable: s,
        builder: (_, _) => MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(theme == 'light' ? Brightness.light : Brightness.dark),
          home: VoiceToasts(v, child: HomeScreen(s, v)),
        ),
      ));
      await size(1400, 900);
      for (final sec in ['home', 'chat']) {
        s.go(sec);
        if (sec == 'chat') {
          final ch = s.channels.firstWhere((c) => c.name == 'chung' && c.deptId != null);
          await t.runAsync(() => s.open('c:${ch.id}'));
        }
        await settle(t);
        await shot(t, 'shell-app-$sec-$theme');
      }
      if (theme == 'dark') {
        // tin nhắn riêng: Trang chủ + cột hồ sơ
        final dm = s.dms.first;
        await t.runAsync(() => s.open('d:${dm.id}'));
        s.go('dm');
        await settle(t);
        await shot(t, 'shell-app-dm');
        s.go('chat');
        await t.runAsync(() => s.open('c:${s.channels.firstWhere((c) => c.name == 'chung' && c.deptId != null).id}'));
        await size(1100, 750);
        await shot(t, 'shell-app-chat-1100');
        await t.tap(find.byTooltip('Thành viên'));
        await settle(t, 6);
        await shot(t, 'shell-app-members-1100');
        await t.tapAt(const Offset(300, 300));
        await settle(t, 4);
        await size(1400, 900);
        // chọn phòng ban
        await t.tap(find.text('Tất cả phòng ban'));
        await settle(t, 6);
        await shot(t, 'shell-app-dsel');
        await t.tapAt(const Offset(900, 500));
        await settle(t, 3);
        // phòng thoại đang nối (máy thử không có WebRTC: dựng trạng thái giả)
        final room = s.channels.firstWhere((c) => c.isVoice && c.deptId == null);
        v.chId = room.id;
        v.confirmed = true;
        v.rosters['${room.id}'] = [{'userId': s.myId}];
        v.open(room.id);
        await settle(t, 3);
        await shot(t, 'shell-app-voice');
        v.chId = null;
        v.rosters.remove('${room.id}');
        v.open(room.id);
        // cửa sổ thấp: gom mục quản lý vào "Thêm"
        s.go('home');
        await size(1100, 650);
        await t.tap(find.byTooltip('Hợp đồng và quản lý'));
        await settle(t, 6);
        await shot(t, 'shell-app-more-1100');
        await t.tapAt(const Offset(900, 300));
        await settle(t, 3);
      }
      await size(390, 844);
      for (final sec in ['home', 'chat']) {
        s.go(sec);
        await settle(t);
        await shot(t, 'shell-app-$sec-390-$theme');
      }
      if (theme == 'dark') {
        s.go('home');
        await settle(t, 3);
        await t.tap(find.text('Thêm'));
        await settle(t, 8);
        await shot(t, 'shell-app-sheet-390');
        Navigator.of(t.element(find.byType(HomeScreen))).pop();
        s.go('chat');
        sideOpen.value = true;
        await settle(t, 6);
        await shot(t, 'shell-app-side-390');
        sideOpen.value = false;
      }
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(minutes: 5));
      v.dispose();
      s.dispose();
      t.view.reset();
    });
  }
}
