import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'store.dart';
import 'theme.dart';
import 'ui/home.dart';
import 'ui/login.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = Store(Api(await SharedPreferences.getInstance()));
  runApp(NeoApp(store));
  store.start();
}

class NeoApp extends StatelessWidget {
  const NeoApp(this.store, {super.key});
  final Store store;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(listenable: store, builder: (context, _) => MaterialApp(
      title: 'NeoBusiness',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: switch (store.theme) { 'dark' => ThemeMode.dark, 'light' => ThemeMode.light, _ => ThemeMode.system },
      home: switch (store.phase) {
        Phase.loading => const Scaffold(body: Center(child: CircularProgressIndicator())),
        Phase.ready => HomeScreen(store),
        _ => LoginScreen(store),
      },
    ));
  }
}
