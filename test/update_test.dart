import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neobusiness/theme.dart';
import 'package:neobusiness/update.dart';

void main() {
  test('isNewer so phiên bản', () {
    expect(isNewer('2.0.1', '2.0.0'), isTrue);
    expect(isNewer('2.1.0', '2.0.9'), isTrue);
    expect(isNewer('10.0.0', '9.9.9'), isTrue);
    expect(isNewer('2.0.0', '2.0.0+5'), isFalse);
    expect(isNewer('2.0.0', '2.0.1'), isFalse);
    expect(isNewer('2.0', '2.0.0'), isFalse);
  });

  for (final w in [390.0, 1400.0]) {
    testWidgets('thẻ "Đã có bản mới" không lỗi bố cục ở ${w.toInt()}px', (t) async {
      t.view.physicalSize = Size(w, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(Brightness.dark),
        builder: (context, child) => UpdateBanner(child: child!),
        home: const Scaffold(body: Text('app')),
      ));
      expect(find.textContaining('Đã có bản mới'), findsNothing);
      updater.version = '9.9.10';
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      updater.notifyListeners();
      await t.pump();
      expect(find.text('Đã có bản mới 9.9.10'), findsOneWidget);
      // dải đẩy nội dung xuống, không đè lên
      expect(t.getTopLeft(find.text('app')).dy, greaterThanOrEqualTo(t.getBottomLeft(find.text('Đã có bản mới 9.9.10')).dy));
      await t.tap(find.text('Để sau'));
      await t.pump();
      expect(find.textContaining('Đã có bản mới'), findsNothing);
    });
  }
}
