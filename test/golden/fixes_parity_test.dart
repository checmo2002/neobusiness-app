// Chụp các chỗ sửa của bản 2.0.1 (danh sách lỗi tester 08/12/2026) để soát bằng mắt.
// NEO_SERVER=http://127.0.0.1:4022 flutter test test/golden/fixes_parity_test.dart → build/shots/fix-*.png
// FIX_SIZE=390x844 để chụp cỡ điện thoại. Cần trên máy chủ thử: một lịch sắp tới, một việc đã duyệt mức Tốt / Xuất sắc.
@Tags(['parity']) // cần máy chủ thử (NEO_SERVER); CI bỏ qua bằng --exclude-tags parity
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neobusiness/theme.dart';
import 'package:neobusiness/ui/home.dart';
import 'package:neobusiness/ui/voice.dart';
import 'package:neobusiness/voice.dart';

import 'shot.dart';

void main() {
  testWidgets('2.0.1 fixes', (t) async {
    await loadFonts();
    final size = (Platform.environment['FIX_SIZE'] ?? '1400x900').split('x').map(double.parse).toList();
    final tag = size[0] < 700 ? '-390' : '';
    askNotifyInTests = true;
    final s = await signIn(t, 'huy@neo.test');
    final v = Voice(s);
    t.view.physicalSize = Size(size[0], size[1]);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(
      ListenableBuilder(
        listenable: s,
        builder: (_, _) => MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(Brightness.dark),
          home: VoiceToasts(v, child: HomeScreen(s, v)),
        ),
      ),
    );
    BuildContext ctx() => t.element(find.byType(HomeScreen));
    Future<void> tap(String text) async {
      final f = find.text(text);
      if (f.evaluate().isNotEmpty) {
        await t.tap(f.last, warnIfMissed: false);
        await settle(t, 6);
      }
    }

    Future<void> closeAll() async {
      final nav = Navigator.of(ctx());
      while (nav.canPop()) {
        nav.pop();
        await settle(t, 2);
      }
    }

    s.go('home');
    await settle(t);
    await shot(t, 'fix-home-notify$tag'); // #20 hỏi bật thông báo, #18 số thành viên không tính Neox

    s.go('calendar');
    await settle(t);
    await shot(t, 'fix-calendar$tag'); // #9 bỏ cột kênh, #11 chấm màu trên điện thoại
    await tap('Buổi họp giao ban tuần với khách');
    await shot(t, 'fix-event-view$tag'); // #7 xem trước, nút Sửa
    await tap('Sửa');
    await shot(t, 'fix-event-edit$tag'); // Xoá tách xa Lưu
    await tap('Xoá');
    await shot(t, 'fix-event-delete$tag'); // hỏi xác nhận
    await closeAll();

    s.go('tasks');
    await settle(t);
    await tap('Toàn bộ');
    await tap('Việc thử 1796410391708');
    await shot(t, 'fix-task-points$tag'); // điểm thưởng theo mức duyệt, #17 ngày giờ chung
    await closeAll();

    s.go('chat');
    await settle(t);
    await shot(t, 'fix-chat$tag'); // #24 tên phòng › # kênh, #19, #18
    t.view.display.size = const Size(1920, 1080); // màn hình máy test của tester
    openShareMenu(ctx(), s, v);
    await settle(t, 6);
    await shot(t, 'fix-share$tag'); // mức cao hơn màn hình bị làm mờ
    await closeAll();

    s.live = false; // #12 mất kết nối
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    s.notifyListeners();
    await t.pump(const Duration(seconds: 4));
    await settle(t, 2);
    await shot(t, 'fix-offline$tag');
    s.live = true;
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    s.notifyListeners();

    t.view.physicalSize = Size(size[0], 2600);
    s.go('admin');
    await settle(t);
    await shot(t, 'fix-admin$tag'); // #6 nhật ký: chữ tiếng Việt, lọc

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 5));
    v.dispose();
    s.dispose();
  });
}
