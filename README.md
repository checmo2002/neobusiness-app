# NeoBusiness (app Flutter)

App làm việc của NEOWORLD cho Windows, macOS, iPhone, Android. Nói chuyện với máy chủ NeoBusiness (`bexapp`) qua cùng API và WebSocket như trang web.
Kế hoạch và tiến độ: `claude/ke-hoach-app-flutter.md` trong dự án NeoBusiness.

## Chạy thử
```
flutter pub get
flutter run -d windows        # hoặc macos / linux / thiết bị Android, iPhone
```
Màn đăng nhập có "Máy chủ khác" để trỏ sang máy chủ thử, ví dụ `http://127.0.0.1:3999`.

## Kiểm thử với máy chủ thử
```
NEO_SERVER=http://127.0.0.1:3999 NEO_EMAIL=... NEO_PW=... flutter test test/live_server_test.dart
```

## Cấu trúc
- `lib/api.dart`: gọi API, giữ cookie phiên `bex_s`, header `X-Bex: 1`, User-Agent `NeoBusinessApp/<phiên bản>`.
- `lib/store.dart`: trạng thái app (công ty, kênh, tin nhắn, chưa đọc) và WebSocket `/ws`, tự nối lại.
- `lib/theme.dart`: màu thương hiệu, khớp biến CSS của web.
- `lib/ui/`: đăng nhập, khung chính, chat.
