// Trang chủ với máy chủ thử (mặc định tài khoản của bản seed e2e):
// NEO_SERVER=http://127.0.0.1:4004 flutter test test/home_live_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:neobusiness/api.dart';
import 'package:neobusiness/notify.dart';
import 'package:neobusiness/store.dart';
import 'package:neobusiness/ui/home_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SilentNotifier extends Notifier {
  @override
  Future<void> init() async {}
  @override
  Future<void> show(String title, String body, String key) async {}
}

Future<void> until(bool Function() ok, String what) async {
  for (var i = 0; i < 80 && !ok(); i++) {
    await Future.delayed(const Duration(milliseconds: 100));
  }
  expect(ok(), isTrue, reason: what);
}

void main() {
  final env = Platform.environment;
  final server = env['NEO_SERVER'];
  test('Trang chủ: tải dữ liệu, thông báo mới và việc được giao hiện ngay', () async {
    SharedPreferences.setMockInitialValues({'server': server!});
    final prefs = await SharedPreferences.getInstance();
    // A xem Trang chủ (nhân viên), B là chủ tịch: đăng thông báo, giao việc
    final a = Store(Api(prefs), notifier: _SilentNotifier());
    await a.login(env['NEO_EMAIL'] ?? 'tranthithuha@neo.test', env['NEO_PW'] ?? 'matkhau123');
    await until(() => a.live, 'A nối WebSocket');
    await prefs.remove('session');
    final b = Store(Api(prefs), notifier: _SilentNotifier());
    await b.login(env['NEO_EMAIL2'] ?? 'huy@neo.test', env['NEO_PW2'] ?? 'matkhau123');
    await until(() => b.live, 'B nối WebSocket');

    // B đặt một lịch toàn công ty trong 2 tuần tới
    final now = DateTime.now().millisecondsSinceEpoch;
    await b.api.post('/api/events', {'title': 'Họp giao ban thử', 'kind': 'meeting', 'deptId': null, 'startAt': now + 3600000, 'endAt': now + 7200000, 'location': 'Phòng 1'});

    final f = HomeFeed(a)..start();
    await until(() => f.announcements != null && f.mine != null && f.updates != null && f.messagesToday != null, 'tải xong dữ liệu Trang chủ');
    await until(() => f.events.any((e) => e['title'] == 'Họp giao ban thử'), 'lịch sắp tới có lịch mới');
    expect(f.voice.keys, containsAll(a.channels.where((c) => c.isVoice).map((c) => c.id)), reason: 'phòng thoại đọc từ bootstrap');
    expect(f.inVoice, 0);
    expect(f.reminders, isA<List>());
    for (final m in f.announcements!) {
      expect(m.conv, startsWith('c:'));
    }
    final today0 = f.messagesToday!;

    // B đăng vào #thông-báo của phòng A -> A thấy ngay (qua WebSocket "message")
    final ch = b.channels.firstWhere((c) => c.name == 'thông-báo' && c.deptId == a.me['deptId']);
    final body = 'Thông báo thử ${DateTime.now().millisecondsSinceEpoch}';
    await b.api.post('/api/channels/${ch.id}/messages', {'body': body});
    await until(() => f.announcements!.any((m) => m.body == body), 'A thấy thông báo mới trên Trang chủ');
    final ann = f.announcements!.firstWhere((m) => m.body == body);
    expect(ann.userId, b.myId);
    expect(a.channelOf(ann.conv)?.name, 'thông-báo');
    expect(f.messagesToday, greaterThan(today0));

    // B giao việc cho A -> "Việc của bạn" có việc đó (qua WebSocket "task")
    final title = 'Việc trang chủ ${DateTime.now().millisecondsSinceEpoch}';
    await b.saveTask({'title': title, 'assigneeId': a.myId, 'points': 5, 'dueAt': now - 3600000});
    await until(() => f.mine!.any((t) => t.title == title), 'A thấy việc mới ở Việc của bạn');
    final t = f.mine!.firstWhere((t) => t.title == title);
    expect(f.mine!.takeWhile((x) => x.overdue), contains(t), reason: 'việc quá hạn lên đầu');
    expect(dueLabel(t), endsWith('quá hạn'));

    // B tạo kế hoạch hạn 3 ngày do A phụ trách -> mục "Kế hoạch cần chú ý" (qua WebSocket "calendar")
    final due = DateTime.now().add(const Duration(days: 3));
    await b.api.post('/api/plans', {'title': 'Kế hoạch thử', 'deptId': a.me['deptId'], 'startDate': now, 'dueDate': DateTime(due.year, due.month, due.day).millisecondsSinceEpoch, 'ownerId': a.myId});
    await until(() => f.plans.any((p) => p['title'] == 'Kế hoạch thử'), 'A thấy kế hoạch mới');
    expect(daysLeft(DateTime.fromMillisecondsSinceEpoch(f.plans.firstWhere((p) => p['title'] == 'Kế hoạch thử')['dueDate'] as int)), 3);

    f.dispose();
    a.dispose();
    b.dispose();
  }, skip: server == null ? 'đặt NEO_SERVER để chạy' : false, timeout: const Timeout(Duration(minutes: 2)));
}
