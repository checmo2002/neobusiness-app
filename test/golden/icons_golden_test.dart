import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neobusiness/ui/icon_paths.dart';
import 'package:neobusiness/ui/icons.dart';

void main() {
  testWidgets('bảng biểu tượng', (t) async {
    t.view.physicalSize = const Size(900, 500);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        color: const Color(0xFF0B0D12),
        child: Wrap(spacing: 12, runSpacing: 12, children: [
          const NeoMark(size: 40, color: Color(0xFFFF6B6B)),
          for (final k in neoIconPaths.keys) NeoIcon(k, size: 24, color: const Color(0xFFC9D1DC)),
        ]),
      ),
    ));
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 500)));
    await t.pump();
    await expectLater(find.byType(Container).first, matchesGoldenFile('icons.png'));
  });
}
