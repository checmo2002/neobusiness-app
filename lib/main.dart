import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'store.dart';
import 'theme.dart';
import 'ui/home.dart';
import 'ui/login.dart';
import 'ui/requests.dart';

// ignore: unused_element
AppLifecycleListener? _life; // giữ tham chiếu để bộ nghe không bị thu hồi

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = Store(Api(await SharedPreferences.getInstance()));
  runApp(NeoApp(store));
  // cửa sổ đang được xem thì không bật thông báo cho cuộc trò chuyện đang mở
  _life = AppLifecycleListener(onStateChange: (st) => store.focused = st == AppLifecycleState.resumed);
  watchRequests(store); // báo "đơn đã duyệt / bị từ chối" kể cả khi chưa mở mục Đơn từ
  store.start();
}

class NeoApp extends StatelessWidget {
  const NeoApp(this.store, {super.key});
  final Store store;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => MaterialApp(
        title: 'NeoBusiness',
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
          Phase.ready => HomeScreen(store),
          _ => LoginScreen(store),
        },
      ),
    );
  }
}
