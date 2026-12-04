import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Cỡ chữ tin nhắn (khoá `fs` do Cài đặt > Giao diện ghi: 14, 15, 17, 19 như web). Chat nghe để đổi ngay.
/// Cài đặt ghi khoá xong thì đặt `msgFontSize.value = v.toDouble()`.
final msgFontSize = ValueNotifier<double>(15);

/// Đọc lại các cài đặt chat đã lưu trên máy.
void loadPrefs(SharedPreferences p) => msgFontSize.value = (p.getInt('fs') ?? 15).toDouble();
