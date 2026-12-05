// NEO_SERVER=http://127.0.0.1:4018 flutter test test/golden/daily_parity_test.dart → build/shots/daily-app-*.png
// DAILY_ONLY=tasks,calendar  DAILY_SIZE=390x844  DAILY_THEME=light  DAILY_USER=tranthithuha  DAILY_TAG=x
@Tags(['parity']) // cần máy chủ thử (NEO_SERVER); CI bỏ qua bằng --exclude-tags parity
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neobusiness/theme.dart';
import 'package:neobusiness/ui/home.dart';
import 'package:neobusiness/ui/voice.dart';
import 'package:neobusiness/voice.dart';

import 'shot.dart';

final env = Platform.environment;

void main() {
  testWidgets('daily pages', (t) async {
    await loadFonts();
    final theme = env['DAILY_THEME'] ?? 'dark';
    final user = env['DAILY_USER'] ?? 'huy';
    final size = (env['DAILY_SIZE'] ?? '1400x900').split('x').map(double.parse).toList();
    final only = (env['DAILY_ONLY'] ?? 'home,tasks,calendar,requests,drive').split(',');
    final tag = env['DAILY_TAG'] ?? '';
    final s = await signIn(t, '$user@neo.test', prefs: {'theme': theme});
    final v = Voice(s);
    t.view.physicalSize = Size(size[0], size[1]);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(ListenableBuilder(
      listenable: s,
      builder: (_, _) => MaterialApp(debugShowCheckedModeBanner: false, theme: buildTheme(theme == 'light' ? Brightness.light : Brightness.dark), home: VoiceToasts(v, child: HomeScreen(s, v))),
    ));
    for (final sec in only) {
      final parts = sec.split(':'); // sec:Text-to-tap
      s.go(parts[0]);
      await settle(t);
      for (final tap in parts.skip(1)) {
        final f = find.text(tap);
        if (f.evaluate().isNotEmpty) {
          await t.tap(f.last, warnIfMissed: false);
          await settle(t, 10);
        }
      }
      await shot(t, 'daily-app-${parts.join('-')}$tag');
      t.state<NavigatorState>(find.byType(Navigator).first).popUntil((r) => r.isFirst);
      await settle(t, 3);
    }
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 5));
    v.dispose();
    s.dispose();
  });
}
