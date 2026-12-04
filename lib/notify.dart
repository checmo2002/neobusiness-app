import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Thông báo hệ thống (Windows, macOS, Linux, Android, iPhone). Lỗi thì bỏ qua: thông báo không được làm hỏng app.
class Notifier {
  final _p = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  int _id = 0;
  void Function(String key)? onTap;

  Future<void> init() async {
    if (defaultTargetPlatform == TargetPlatform.linux) return; // Linux chỉ dùng để dựng thử; không phải nền tảng phát hành
    try {
      _ready =
          await _p.initialize(
            settings: const InitializationSettings(
              android: AndroidInitializationSettings('@mipmap/ic_launcher'),
              iOS: DarwinInitializationSettings(),
              macOS: DarwinInitializationSettings(),
              linux: LinuxInitializationSettings(defaultActionName: 'Mở'),
              // AUMID khác app Electron cũ (vn.neoworld.neobusiness): hai app không giành thông báo / nút thanh tác vụ
              windows: WindowsInitializationSettings(appName: 'NeoBusiness', appUserModelId: 'vn.neoworld.neobusiness.app', guid: '6f1c2b0e-3d4a-4c8e-9a51-2b7d0e9c4f11'),
            ),
            onDidReceiveNotificationResponse: (r) {
              if (r.payload != null) onTap?.call(r.payload!);
            },
          ) ??
          false;
      if (defaultTargetPlatform == TargetPlatform.android) {
        await _p.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
      }
    } catch (_) {
      _ready = false;
    }
  }

  /// Hiện thông báo nếu người dùng bật "Thông báo trên màn hình" (khoá `notify`, mặc định tắt như web).
  Future<void> show(String title, String body, String key) async {
    if ((await SharedPreferences.getInstance()).getBool('notify') ?? false) await display(title, body.length > 160 ? body.substring(0, 160) : body, key);
  }

  /// Hiện thật lên hệ thống (không xét cài đặt).
  Future<void> display(String title, String body, String key) async {
    if (!_ready) return;
    try {
      await _p.show(
        id: _id++ % 1000,
        title: title,
        body: body,
        payload: key,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails('chat', 'Tin nhắn', importance: Importance.high, priority: Priority.high),
          iOS: DarwinNotificationDetails(),
          macOS: DarwinNotificationDetails(),
        ),
      );
    } catch (_) {}
  }
}
