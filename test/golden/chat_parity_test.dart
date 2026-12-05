// NEO_SERVER=http://127.0.0.1:4017 flutter test test/golden/chat_parity_test.dart → build/shots/chat-app-*.png
// CHAT_SHOTS=ch,empty,dm,phone,voice chọn ảnh cần chụp (mặc định: tất cả).
@Tags(['parity']) // cần máy chủ thử (NEO_SERVER); CI bỏ qua bằng --exclude-tags parity
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neobusiness/store.dart';
import 'package:neobusiness/theme.dart';
import 'package:neobusiness/ui/chat.dart';
import 'package:neobusiness/ui/common.dart';
import 'package:neobusiness/ui/icons.dart';
import 'package:neobusiness/ui/voice.dart';
import 'package:neobusiness/voice.dart';

import 'shot.dart';

final want = (Platform.environment['CHAT_SHOTS'] ?? 'ch,empty,dm,phone,voice').split(',');

Future<void> app(WidgetTester t, Store s, Voice v, String theme, Widget Function() home) => t.pumpWidget(ListenableBuilder(
  listenable: s,
  builder: (_, _) => MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(theme == 'light' ? Brightness.light : Brightness.dark), home: VoiceToasts(v, child: home())),
));

Future<void> done(WidgetTester t, Store s, Voice v) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(minutes: 5));
  v.dispose();
  s.dispose();
}

/// Khung giả thay cột trái (72 + 264) và cột thành viên (240) của web, để ChatPane đúng chỗ như trên web mà không phụ thuộc home.dart.
class _Frame extends StatelessWidget {
  const _Frame();
  static Store? s;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Scaffold(
      body: Row(children: [
        Container(width: 335, color: n.side),
        Container(width: 1, color: n.line),
        Expanded(child: ChatPane(s!)),
        Container(width: 1, color: n.line),
        Container(width: 239, color: n.side),
      ]),
    );
  }
}

void main() {
  debugDisableShadows = false; // bóng mờ như trên máy thật (mặc định bài thử vẽ bóng cứng)
  for (final theme in ['dark', 'light']) {
    testWidgets('chat desktop $theme', (t) async {
      await loadFonts();
      final s = await signIn(t, 'huy@neo.test', prefs: {'theme': theme});
      final v = Voice(s);
      _Frame.s = s;
      t.view.physicalSize = const Size(1400, 900);
      t.view.devicePixelRatio = 1;
      await app(t, s, v, theme, () => const _Frame());
      s.go('chat');
      for (final (name, key) in [('ch', 'c:1'), ('empty', 'c:4'), ('dm', 'd:4')]) {
        if (!want.contains(name)) continue;
        await t.runAsync(() => s.open(key));
        await settle(t, 14);
        await shot(t, 'chat-app-$name-$theme');
        if (name != 'ch' || theme != 'dark') continue;
        // hộp thoại: hồ sơ, tin ghim, tìm tin, xem ảnh lớn
        final nav = t.state<NavigatorState>(find.byType(Navigator).first);
        await t.tap(find.descendant(of: find.byType(MessageTile), matching: find.byType(Avatar)).first);
        await settle(t, 6);
        await shot(t, 'chat-app-profile');
        nav.pop();
        await settle(t, 3);
        await t.tap(find.byTooltip('Tin đã ghim'));
        await settle(t, 6);
        await shot(t, 'chat-app-pins');
        nav.pop();
        await settle(t, 3);
        await t.tap(find.byTooltip('Tìm tin nhắn (Ctrl+K)'));
        await settle(t, 3);
        await t.enterText(find.byType(TextField).last, 'phối cảnh');
        await settle(t, 8);
        await shot(t, 'chat-app-search');
        nav.pop();
        await settle(t, 3);
        await t.tap(find.byWidgetPredicate((w) => w is Image && w.fit == BoxFit.cover).first);
        await settle(t, 6);
        await shot(t, 'chat-app-lightbox');
        nav.pop();
        await settle(t, 3);
        // bấm trích dẫn trả lời: cuộn tới tin gốc và nháy nền
        await t.tap(find.descendant(of: find.byType(MessageTile), matching: find.byWidgetPredicate((w) => w is NeoIcon && w.name == 'reply')).first);
        for (var i = 0; i < 4; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(find.byWidgetPredicate((w) => w is MessageTile && w.flash), findsOneWidget);
        await shot(t, 'chat-app-jump');
      }
      await done(t, s, v);
    });
    testWidgets('chat phone $theme', (t) async {
      if (!want.contains('phone')) return;
      await loadFonts();
      final s = await signIn(t, 'huy@neo.test', prefs: {'theme': theme});
      final v = Voice(s);
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      await t.runAsync(() => s.open('c:1'));
      await app(t, s, v, theme, () => Scaffold(body: SafeArea(child: ChatPane(s, showBack: true))));
      await settle(t, 14);
      await shot(t, 'chat-app-phone-$theme');
      await t.runAsync(() => s.open('d:4'));
      await settle(t, 8);
      await shot(t, 'chat-app-phonedm-$theme');
      await done(t, s, v);
    });
  }
  testWidgets('voice stage', (t) async {
    if (!want.contains('voice')) return;
    await loadFonts();
    final s = await signIn(t, 'huy@neo.test');
    final v = Voice(s);
    t.view.physicalSize = const Size(1400, 900);
    t.view.devicePixelRatio = 1;
    Widget frame() => Builder(builder: (c) => Scaffold(body: Row(children: [Container(width: 335, color: c.neo.side), Container(width: 1, color: c.neo.line), Expanded(child: VoiceStage(s, v))])));
    v.open(2); // sảnh-chung, chưa vào: phòng chờ
    await app(t, s, v, 'dark', frame);
    await settle(t, 6);
    await shot(t, 'chat-app-voice-lobby');
    v.open(5); // phòng họp
    await settle(t, 4);
    await shot(t, 'chat-app-voice-lobby-meet');
    // đã vào (giả lập, không cần WebRTC): một mình, rồi bốn người
    v.chId = 2;
    v.viewing = 2;
    v.confirmed = true;
    v.rosters['2'] = [{'userId': 2, 'muted': false, 'ai': true}];
    v.notifyListeners();
    await settle(t, 6);
    await shot(t, 'chat-app-voice-stage');
    v.rosters['2'] = [
      {'userId': 2, 'ai': true},
      {'userId': 3, 'muted': true},
      {'userId': 4, 'deafened': true, 'muted': true},
      {'userId': 5, 'screen': false},
    ];
    v.speaking.add(3);
    v.notifyListeners();
    await settle(t, 6);
    await shot(t, 'chat-app-voice-stage4');
    t.view.physicalSize = const Size(390, 844);
    await t.pumpWidget(const SizedBox());
    await app(t, s, v, 'dark', () => Scaffold(body: SafeArea(child: VoiceStage(s, v, showBack: true))));
    await settle(t, 4);
    await shot(t, 'chat-app-voice-phone');
    v.chId = null;
    v.rosters.clear();
    await done(t, s, v);
  });
}
