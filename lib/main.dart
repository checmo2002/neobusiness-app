import 'dart:ui' show AppExitResponse;

import 'package:app_links/app_links.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'deeplink.dart';
import 'prefs.dart';
import 'store.dart';
import 'theme.dart';
import 'ui/home.dart';
import 'ui/login.dart';
import 'ui/personal.dart';
import 'ui/requests.dart';
import 'ui/titlebar.dart';
import 'ui/voice.dart';
import 'update.dart';
import 'voice.dart';

// ignore: unused_element
AppLifecycleListener? _life; // giữ tham chiếu để bộ nghe không bị thu hồi
// ignore: unused_element
DeepLinks? _links;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  loadPrefs(prefs);
  await initTitleBar(); // Windows / macOS: thanh tiêu đề tự vẽ (ui/titlebar.dart)
  appVersion = (await PackageInfo.fromPlatform()).version; // User-Agent NeoBusinessApp/<phiên bản>
  final store = Store(Api(prefs));
  final voice = Voice(store);
  runApp(NeoApp(store, voice));
  // link mời / đặt lại mật khẩu / đăng nhập QR mở app (lúc khởi động và khi đang chạy)
  _links = DeepLinks(store)..start(AppLinks().uriLinkStream);
  // cửa sổ đang được xem thì không bật thông báo cho cuộc trò chuyện đang mở
  _life = AppLifecycleListener(
    onStateChange: (st) => store.focused = st == AppLifecycleState.resumed,
    // đóng app khi đang trong phòng: rời phòng và gửi nốt đoạn ghi âm AI (chờ tối đa vài giây)
    onExitRequested: () async {
      await voice.leave().timeout(const Duration(seconds: 3), onTimeout: () {});
      await voice.recFlush?.timeout(const Duration(seconds: 8), onTimeout: () {});
      return AppExitResponse.exit;
    },
  );
  watchRequests(store); // báo "đơn đã duyệt / bị từ chối" kể cả khi chưa mở mục Đơn từ
  store.start();
}

class NeoApp extends StatelessWidget {
  const NeoApp(this.store, this.voice, {super.key});
  final Store store;
  final Voice voice; // không gộp vào listenable: báo nhiều lần mỗi giây khi có người nói

  String _title() {
    final n = store.phase == Phase.ready ? store.unread.values.fold(0, (a, b) => a + b) : 0;
    return '${n > 0 ? '($n) ' : ''}NeoBusiness';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => MaterialApp(
        title: 'NeoBusiness',
        navigatorKey: navKey,
        // thanh tiêu đề riêng (máy tính) bọc mọi màn hình, kể cả đăng nhập; tên như document.title của web
        builder: (context, child) => TitleBar(title: _title(), child: UpdateBanner(child: child!)),
        debugShowCheckedModeBanner: false,
      // lịch chọn ngày, giờ… bằng tiếng Việt
      locale: const Locale('vi'),
      supportedLocales: const [Locale('vi'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        themeMode: switch (store.theme) {
          'dark' => ThemeMode.dark,
          'light' => ThemeMode.light,
          _ => ThemeMode.system,
        },
        home: switch (store.phase) {
          Phase.loading => const Scaffold(body: Center(child: CircularProgressIndicator())),
          Phase.ready => VoiceToasts(voice, child: HomeScreen(store, voice)),
          Phase.noCompany => PersonalShell(store),
          _ => LoginScreen(store),
        },
      ),
    );
  }
}
