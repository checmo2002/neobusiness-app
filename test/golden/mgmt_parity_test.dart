// NEO_SERVER=http://127.0.0.1:4019 flutter test test/golden/mgmt_parity_test.dart → build/shots/mgmt-app-*.png
// MGMT_ONLY=tasks,calendar  MGMT_SIZE=390x844  MGMT_THEME=light  MGMT_USER=tranthithuha  MGMT_TAG=x
@Tags(['parity']) // cần máy chủ thử (NEO_SERVER); CI bỏ qua bằng --exclude-tags parity
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neobusiness/theme.dart';
import 'package:neobusiness/ui/admin.dart';
import 'package:neobusiness/ui/home.dart';
import 'package:neobusiness/ui/voice.dart';
import 'package:neobusiness/voice.dart';

import 'shot.dart';

final env = Platform.environment;

void main() {
  testWidgets('mgmt pages', (t) async {
    await loadFonts();
    final theme = env['MGMT_THEME'] ?? 'dark';
    final user = env['MGMT_USER'] ?? 'huy';
    final size = (env['MGMT_SIZE'] ?? '1400x900').split('x').map(double.parse).toList();
    final only = (env['MGMT_ONLY'] ?? 'people,jobs,contracts,cash,dash,admin,company').split(',');
    final tag = env['MGMT_TAG'] ?? '';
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
        if (tap.startsWith('#team')) {
          final ctx = t.element(find.byType(HomeScreen));
          showTeamDialog(ctx, s, teamId: tap == '#team' ? 1 : null);
          await settle(t, 6);
          continue;
        }
        if (tap == '#allteams') {
          showAllTeamsDialog(t.element(find.byType(HomeScreen)), s);
          await settle(t, 6);
          continue;
        }
        final f = find.text(tap);
        if (f.evaluate().isNotEmpty) {
          await t.tap(f.first, warnIfMissed: false);
          await settle(t, 6);
        }
      }
      await shot(t, 'mgmt-app-${parts.join('-').replaceAll('#', '').replaceAll(' ', '_')}$tag');
      // đóng hộp thoại còn mở trước mục sau
      final nav = Navigator.of(t.element(find.byType(HomeScreen)));
      while (nav.canPop()) {
        nav.pop();
        await settle(t, 2);
      }
    }
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 5));
    v.dispose();
    s.dispose();
  });
}
