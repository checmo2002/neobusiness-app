// Chạy với máy chủ thử: NEO_SERVER=http://127.0.0.1:3999 NEO_EMAIL=... NEO_PW=... flutter test test/live_server_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:neobusiness/api.dart';
import 'package:neobusiness/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final server = Platform.environment['NEO_SERVER'];
  test('đăng nhập, tải công ty, gửi và nhận tin qua WebSocket', () async {
    SharedPreferences.setMockInitialValues({'server': server!});
    final a = Store(Api(await SharedPreferences.getInstance()));
    await a.login(Platform.environment['NEO_EMAIL']!, Platform.environment['NEO_PW']!);
    expect(a.phase, Phase.ready);
    expect(a.channels, isNotEmpty);
    expect(a.channelId, isNotNull);
    // chờ WebSocket nối
    for (var i = 0; i < 50 && !a.live; i++) {
      await Future.delayed(const Duration(milliseconds: 100));
    }
    expect(a.live, isTrue, reason: 'WebSocket phải nối được khi không gửi Origin');
    final before = a.messages[a.channelId]!.length;
    final text = 'thử app Flutter ${DateTime.now().millisecondsSinceEpoch}';
    await a.send(text);
    expect(a.messages[a.channelId]!.last.body, text);
    expect(a.messages[a.channelId]!.length, before + 1, reason: 'tin vừa gửi không bị nhân đôi khi WebSocket báo lại');
    await Future.delayed(const Duration(milliseconds: 500));
    expect(a.messages[a.channelId]!.where((m) => m.body == text).length, 1);
    // phiên vẫn giữ sau khi mở lại app
    final b = Store(Api(await SharedPreferences.getInstance()));
    await b.start();
    expect(b.phase, Phase.ready);
    await a.logout();
    expect(a.phase, Phase.signedOut);
    b.dispose();
  }, skip: server == null ? 'đặt NEO_SERVER để chạy' : false);
}
