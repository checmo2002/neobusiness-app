// Dựng cả app (HomeScreen + phòng thoại) với máy chủ thật, đi qua từng mục ở cỡ máy tính và điện thoại: không lỗi bố cục, không tràn.
// NEO_SERVER=http://127.0.0.1:4011 flutter test test/app_shell_live_test.dart
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neobusiness/api.dart';
import 'package:neobusiness/notify.dart';
import 'package:neobusiness/store.dart';
import 'package:neobusiness/theme.dart';
import 'package:neobusiness/ui/home.dart';
import 'package:neobusiness/ui/voice.dart';
import 'package:neobusiness/voice.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'golden/shot.dart' show loadFonts;

class _SilentNotifier extends Notifier {
  @override
  Future<void> init() async {}
  @override
  Future<void> show(String title, String body, String key) async {}
}

final server = Platform.environment['NEO_SERVER'];

void main() {
  testWidgets('mọi mục của app vẽ được: quản trị và nhân viên, máy tính và điện thoại', (t) async {
    HttpOverrides.global = null;
    await loadFonts(); // chữ thật (Be Vietnam Pro): chữ ô vuông mặc định của bài thử rộng hơn và báo tràn giả
    for (final email in ['huy@neo.test', 'tranthithuha@neo.test']) {
      SharedPreferences.setMockInitialValues({'server': server!});
      final prefs = await SharedPreferences.getInstance();
      final s = Store(Api(prefs), notifier: _SilentNotifier());
      await t.runAsync(() async {
        await s.login(email, 'matkhau123');
        for (var i = 0; i < 60 && !s.live; i++) {
          await Future.delayed(const Duration(milliseconds: 100));
        }
      });
      expect(s.phase, Phase.ready, reason: email);
      final v = Voice(s);
      Future<void> settle() async {
        for (var i = 0; i < 8; i++) {
          await t.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
          await t.pump(const Duration(milliseconds: 50));
        }
      }

      void noError(String what) {
        var ex = t.takeException();
        if (ex is MissingPluginException) ex = null; // máy kiểm thử không có WebRTC
        if (ex != null) debugPrint('XX $what ${ex is FlutterError ? ex.diagnostics.map((d) => d.toStringDeep()).join('\n') : ex}');
        expect(ex, isNull, reason: what);
      }

      for (final size in [const Size(1400, 900), const Size(390, 844)]) {
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        await t.pumpWidget(ListenableBuilder(
          listenable: s,
          builder: (_, _) => MaterialApp(theme: buildTheme(Brightness.dark), home: VoiceToasts(v, child: HomeScreen(s, v))),
        ));
        await settle();
        final secs = [...visibleSections(s).map((x) => x.$1), 'settings', if (s.me['isAdmin'] == true) 'company'];
        for (final sec in secs) {
          s.go(sec);
          await settle();
          noError('$email ${size.width} $sec');
        }
        // phòng thoại: mở phòng chờ (không vào thật, máy thử không có micro)
        final room = s.channels.where((c) => c.isVoice).firstOrNull;
        if (room != null && size.width >= 760) {
          v.open(room.id);
          s.go('voice');
          await settle();
          expect(find.text('Vào phòng'), findsWidgets, reason: 'phòng chờ');
          noError('$email voice');
        }
        s.go('chat');
        await settle();
      }
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(minutes: 5)); // hết các hẹn giờ một lần (thông báo nổi, gom tải lại)
      v.dispose();
      s.dispose();
    }
    t.view.reset();
  }, skip: server == null);
}
