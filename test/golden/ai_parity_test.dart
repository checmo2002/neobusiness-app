// AI biên bản họp: nhãn ĐANG GHI ÂM ở phòng, REC ở danh sách kênh / thẻ thoại, kênh biên bản chỉ đọc. So với web (/tmp/appai/web-shots.mjs).
// Máy chủ thử BEX_AI_MOCK=1 với phòng họp 14 đang ghi âm (Khôi + Tuấn trong phòng) và đã có một biên bản.
// NEO_SERVER=http://127.0.0.1:4031 flutter test test/golden/ai_parity_test.dart → build/shots/ai-app-*.png
@Tags(['parity']) // cần máy chủ thử (NEO_SERVER); CI bỏ qua bằng --exclude-tags parity
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neobusiness/theme.dart';
import 'package:neobusiness/ui/home.dart';
import 'package:neobusiness/ui/voice.dart';
import 'package:neobusiness/voice.dart';

import 'shot.dart';

void main() {
  testWidgets('AI biên bản họp', (t) async {
    await loadFonts();
    Voice.fakeMic = () => const Stream<Uint8List>.empty();
    final s = await signIn(t, 'leminhkhoi@neo.test');
    final v = Voice(s);
    Future<void> size(double w, double h) async {
      t.view.physicalSize = Size(w, h);
      t.view.devicePixelRatio = 1;
      await settle(t, 4);
    }

    await t.pumpWidget(ListenableBuilder(
      listenable: s,
      builder: (_, _) => MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(Brightness.dark), home: VoiceToasts(v, child: HomeScreen(s, v))),
    ));
    await size(1400, 900);
    expect(v.recOf(14), isNotNull, reason: 'phòng 14 đang ghi (bootstrap voiceRec)');
    // đã vào phòng 14 (bài thử không có WebRTC: dựng trạng thái giả, danh sách người lấy từ máy chủ)
    v.chId = 14;
    v.confirmed = true;
    v.noMic = true;
    s.go('voice');
    v.open(14);
    await settle(t, 6);
    expect(find.text('Cuộc họp đang được ghi âm để AI viết biên bản (bạn đã bật)'), findsOneWidget);
    ScaffoldMessenger.of(t.element(find.byType(HomeScreen))).removeCurrentSnackBar(); // ảnh web chụp sau khi toast tắt
    await settle(t, 2);
    await shot(t, 'ai-app-stage-rec-1400');
    s.go('chat');
    await t.runAsync(() => s.open('c:${s.channels.firstWhere((c) => c.name == 'toàn-công-ty').id}'));
    await settle(t, 6);
    await shot(t, 'ai-app-chanlist-rec-1400');
    final notes = s.channels.firstWhere((c) => c.j['ai'] == true);
    await t.runAsync(() => s.open('c:${notes.id}'));
    await settle(t, 8);
    await shot(t, 'ai-app-notes-1400');
    expect(find.text('Chỉ trợ lý AI đăng trong kênh này. Bạn vẫn đọc và thả cảm xúc được.'), findsOneWidget);
    expect(find.byType(TextField), findsNothing, reason: 'không có ô soạn tin');
    await size(390, 844);
    await settle(t, 6);
    await shot(t, 'ai-app-notes-390');
    s.go('voice');
    v.open(14);
    await settle(t, 6);
    await shot(t, 'ai-app-stage-rec-390');

    v.chId = null;
    if (t.takeException() is! MissingPluginException?) fail('lỗi ngoài WebRTC'); // máy kiểm thử không có WebRTC
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 5));
    v.dispose();
    s.dispose();
  });
}
