import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neobusiness/api.dart';
import 'package:neobusiness/store.dart';
import 'package:neobusiness/theme.dart';
import 'package:neobusiness/ui/home_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<(Store, HomeFeed)> _fake() async {
  SharedPreferences.setMockInitialValues({'server': 'http://127.0.0.1:9'});
  final s = Store(Api(await SharedPreferences.getInstance()));
  final now = DateTime.now().millisecondsSinceEpoch;
  s.me = {'id': 1, 'name': 'Nguyễn Quốc Huy', 'deptId': 2, 'isAdmin': true};
  s.company = {'id': 1, 'name': 'NEOWORLD', 'description': 'Công ty truyền thông công nghệ', 'badge': 'gold', 'badgeName': 'Vàng', 'accent': '#D0313A', 'slides': []};
  s.departments = [{'id': 2, 'name': 'Thiết kế'}];
  for (final u in [(1, 'Nguyễn Quốc Huy'), (2, 'Trần Thị Thu Hà'), (3, 'Lê Minh Khôi')]) {
    s.users[u.$1] = User({'id': u.$1, 'name': u.$2});
  }
  s.online = {1, 2};
  s.channels = [Channel({'id': 10, 'name': 'thông-báo', 'kind': 'text', 'deptId': 2}), Channel({'id': 11, 'name': 'phòng-họp', 'kind': 'voice', 'deptId': null})];
  s.dms = [DmThread({'id': 7, 'other': {'id': 3, 'name': 'Lê Minh Khôi'}, 'last': {'userId': 3, 'body': 'Chiều nay họp nhé', 'at': now}, 'unread': 2})];
  s.unread['d:7'] = 2;
  s.boot = {
    'voice': {'11': [{'userId': 2, 'screen': true}]},
    'reminders': [{'kind': 'birthday', 'userId': 2, 'name': 'Trần Thị Thu Hà', 'day': '2026-12-05', 'inDays': 0}],
    'teams': [],
  };
  final f = HomeFeed(s)
    ..announcements = [Message({'id': 1, 'channelId': 10, 'userId': 1, 'body': 'Thứ Sáu nghỉ sớm', 'at': now})]
    ..messagesToday = 12
    ..mine = [Task({'id': 5, 'title': 'Brochure Ecolife', 'assigneeId': 1, 'creatorId': 2, 'status': 'todo', 'dueAt': now - 3600000, 'overdue': true})]
    ..review = [Task({'id': 6, 'title': 'Phối cảnh 3D', 'assigneeId': 2, 'creatorId': 1, 'status': 'review'})]
    ..updates = [{'id': 3, 'version': '1.4.1', 'title': 'Trang chủ mới', 'body': 'Nhanh hơn', 'tag': 'new', 'at': now}]
    ..events = [{'id': 1, 'title': 'Họp giao ban', 'kind': 'meeting', 'deptId': null, 'startAt': now + 3600000, 'endAt': now + 7200000, 'allDay': false, 'location': 'Phòng 1'}]
    ..plans = [{'id': 1, 'title': 'Ra mắt web', 'deptId': 2, 'status': 'doing', 'progress': 40, 'ownerId': 1, 'dueDate': now + 2 * 86400000}];
  return (s, f);
}

final joined = <int>[];
Widget _app(Store s, HomeFeed f) => MaterialApp(theme: buildTheme(Brightness.dark), home: Scaffold(body: HomePage(s, feed: f, onVoice: joined.add)));

void main() {
  for (final size in [const Size(1500, 1000), const Size(1100, 900), const Size(390, 844)]) {
    testWidgets('Trang chủ hiện đủ các ô, không tràn (${size.width.toInt()}px)', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final (s, f) = await _fake();
      await t.pumpWidget(_app(s, f));
      await t.pumpAndSettle();
      expect(find.text('Trang chủ'), findsOneWidget);
      expect(find.textContaining('Huy!'), findsOneWidget);
      expect(find.text('NEOWORLD'), findsOneWidget);
      expect(find.text('Brochure Ecolife'), findsOneWidget);
      expect(find.textContaining('quá hạn'), findsOneWidget);
      expect(find.text('Chờ bạn duyệt · Trần Thị Thu Hà'), findsOneWidget);
      expect(find.text('1 mới'), findsOneWidget);
      await t.scrollUntilVisible(find.text('Đồng nghiệp đang trực tuyến'), 300);
      for (final x in ['Họp giao ban', 'KẾ HOẠCH CẦN CHÚ Ý', 'Ra mắt web', 'Nhắc nhở', 'Thứ Sáu nghỉ sớm', 'phòng-họp', 'Vào', 'Lê Minh Khôi', 'Chiều nay họp nhé', 'Hà']) {
        expect(find.text(x), findsWidgets, reason: x);
      }
      expect(find.textContaining('Sinh nhật hôm nay'), findsOneWidget);
      expect(find.textContaining('đang chia sẻ màn hình'), findsOneWidget);
      expect(t.takeException(), isNull);
      f.dispose();
    });
  }

  testWidgets('Xem tất cả cập nhật thì hết nhãn "mới"; Vào phòng thoại gọi onVoice', (t) async {
    t.view.physicalSize = const Size(1500, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final (s, f) = await _fake();
    await t.pumpWidget(_app(s, f));
    await t.tap(find.text('Xem tất cả cập nhật'));
    await t.pumpAndSettle();
    expect(find.text('Có gì mới trên NeoBusiness'), findsOneWidget);
    expect(find.text('1 mới'), findsNothing);
    expect((await SharedPreferences.getInstance()).getString('bex-news'), '3');
    await t.tap(find.byTooltip('Đóng'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Vào'), 300);
    await t.tap(find.text('Vào'));
    await t.pump();
    expect(joined, isNotEmpty);
    f.dispose();
  });

  testWidgets('Banner chạy: 6 giây đổi, vuốt để đổi, giảm chuyển động thì không tự chạy', (t) async {
    t.view.physicalSize = const Size(1500, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final (s, f) = await _fake();
    s.company = {...s.company, 'slides': [{'img': '/u/a.jpg', 'link': ''}, {'img': '/u/b.jpg', 'link': 'https://example.com'}]};
    double op(int k) => t.widget<AnimatedOpacity>(find.byType(AnimatedOpacity).at(k)).opacity;
    await t.pumpWidget(_app(s, f));
    expect([op(0), op(1)], [1, 0]);
    await t.pump(const Duration(seconds: 6));
    expect([op(0), op(1)], [0, 1]);
    await t.drag(find.byType(HeroSlides), const Offset(120, 0));
    await t.pump();
    expect([op(0), op(1)], [1, 0], reason: 'vuốt sang phải về banner trước');
    await t.tap(find.bySemanticsLabel('Xem banner 2'));
    await t.pump();
    expect(op(1), 1);
    await t.pumpWidget(const SizedBox());
    t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await t.pumpWidget(_app(s, f));
    await t.pump(const Duration(seconds: 13));
    expect([op(0), op(1)], [1, 0], reason: 'không tự chạy');
    f.dispose();
  });
}
