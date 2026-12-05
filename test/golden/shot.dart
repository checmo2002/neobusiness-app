// Chụp màn hình app mới với máy chủ thật để so từng điểm ảnh với web (tool/web_shot.mjs).
// Dùng trong các bài thử test/golden/*_parity_test.dart.
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/rendering.dart' show OffsetLayer;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:neobusiness/api.dart';
import 'package:neobusiness/notify.dart';
import 'package:neobusiness/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SilentNotifier extends Notifier {
  @override
  Future<void> init() async {}
  @override
  Future<void> show(String title, String body, String key) async {}
}

final server = Platform.environment['NEO_SERVER'] ?? 'http://127.0.0.1:4015';

/// Nạp Be Vietnam Pro thật (bài thử mặc định vẽ chữ bằng ô vuông).
Future<void> loadFonts() async {
  final l = FontLoader('BeVietnamPro');
  for (final f in Directory('assets/fonts').listSync().whereType<File>().where((f) => f.path.endsWith('.ttf'))) {
    l.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
  }
  await l.load();
}

/// Đăng nhập thật, chờ WebSocket nối.
Future<Store> signIn(WidgetTester t, String email, {Map<String, Object> prefs = const {}}) async {
  HttpOverrides.global = null;
  SharedPreferences.setMockInitialValues({'server': server, 'theme': 'dark', ...prefs});
  final p = await SharedPreferences.getInstance();
  final s = Store(Api(p), notifier: SilentNotifier());
  await t.runAsync(() async {
    await s.login(email, 'matkhau123');
    for (var i = 0; i < 60 && !s.live; i++) {
      await Future.delayed(const Duration(milliseconds: 100));
    }
  });
  return s;
}

/// Đợi mạng + vẽ xong (ảnh, tải dữ liệu trang).
Future<void> settle(WidgetTester t, [int rounds = 10]) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

/// Lưu ảnh màn hình hiện tại vào build/shots/`name`.png (không so golden).
Future<void> shot(WidgetTester t, String name) async {
  final el = t.binding.rootElement!;
  final ro = el.renderObject!;
  // ignore: invalid_use_of_protected_member
  final layer = ro.debugLayer! as OffsetLayer;
  final img = await t.runAsync(() => layer.toImage(Offset.zero & t.view.physicalSize / t.view.devicePixelRatio, pixelRatio: t.view.devicePixelRatio));
  final bytes = await t.runAsync(() => img!.toByteData(format: ImageByteFormat.png));
  Directory('build/shots').createSync(recursive: true);
  File('build/shots/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
}
