// Chạy với máy chủ thử:
// NEO_SERVER=http://127.0.0.1:3999 NEO_EMAIL=... NEO_PW=... NEO_EMAIL2=... NEO_PW2=... flutter test test/live_server_test.dart
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:neobusiness/api.dart';
import 'package:neobusiness/notify.dart';
import 'package:neobusiness/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SilentNotifier extends Notifier {
  final shown = <String>[];
  @override
  Future<void> init() async {}
  @override
  Future<void> show(String title, String body, String key) async => shown.add('$title|$body');
}

Future<void> until(bool Function() ok, String what) async {
  for (var i = 0; i < 60 && !ok(); i++) {
    await Future.delayed(const Duration(milliseconds: 100));
  }
  expect(ok(), isTrue, reason: what);
}

void main() {
  final env = Platform.environment;
  final server = env['NEO_SERVER'];
  test('đăng nhập, chat kênh, tin nhắn riêng, cảm xúc, sửa, xoá, gửi tệp', () async {
    SharedPreferences.setMockInitialValues({'server': server!});
    final prefs = await SharedPreferences.getInstance();
    final a = Store(Api(prefs), notifier: _SilentNotifier());
    await a.login(env['NEO_EMAIL']!, env['NEO_PW']!);
    expect(a.phase, Phase.ready);
    await until(() => a.live, 'A nối WebSocket');

    // người thứ hai: Api giữ phiên trong bộ nhớ riêng; xoá phiên của A khỏi SharedPreferences dùng chung trước khi đăng nhập
    await prefs.remove('session');
    final bn = _SilentNotifier();
    final b = Store(Api(prefs), notifier: bn);
    await b.login(env['NEO_EMAIL2']!, env['NEO_PW2']!);
    await until(() => b.live, 'B nối WebSocket');
    b.focused = false; // như web: thông báo hệ thống chỉ khi cửa sổ app không được xem

    // kênh chung: A gửi, B thấy ngay
    final ch = a.conv!;
    await b.open(ch);
    final text = 'thử app Flutter ${DateTime.now().millisecondsSinceEpoch}';
    await a.send(text);
    expect(a.messages[ch]!.where((m) => m.body == text).length, 1, reason: 'không nhân đôi');
    await until(() => b.messages[ch]!.any((m) => m.body == text), 'B nhận tin kênh qua WebSocket');

    // cảm xúc, sửa, xoá
    final mine = a.messages[ch]!.lastWhere((m) => m.body == text);
    await a.react(mine, '👍');
    await until(() => b.messages[ch]!.firstWhere((m) => m.id == mine.id).reactions['👍']?.contains(a.myId) == true, 'B thấy cảm xúc');
    await a.edit(mine, '$text (sửa)');
    await until(() => b.messages[ch]!.firstWhere((m) => m.id == mine.id).edited, 'B thấy tin đã sửa');
    await a.delete(a.messages[ch]!.firstWhere((m) => m.id == mine.id));
    await until(() => b.messages[ch]!.firstWhere((m) => m.id == mine.id).deleted, 'B thấy tin đã xoá');

    // tin nhắn riêng + tệp: B đang xem kênh khác nên có thông báo và số chưa đọc
    await a.openDmWith(b.myId);
    final dmKey = a.conv!;
    await a.send('chào riêng', files: [PendingFile('ghi-chu.txt', Uint8List.fromList('nội dung thử'.codeUnits))]);
    await until(() => b.unread[dmKey] == 1, 'B có 1 tin riêng chưa đọc');
    expect(bn.shown.any((s) => s.contains('chào riêng')), isTrue, reason: 'B được báo thông báo');
    await b.open(dmKey);
    final got = b.messages[dmKey]!.last;
    expect(got.body, 'chào riêng');
    expect(got.files.single['name'], 'ghi-chu.txt');
    expect(b.unread[dmKey], isNull);

    // công việc: A giao cho B, B làm và nộp, A duyệt "Tốt", B thấy xong và được điểm
    await b.loadTasks('mine');
    final title = 'Việc thử ${DateTime.now().millisecondsSinceEpoch}';
    await a.saveTask({'title': title, 'assigneeId': b.myId, 'points': 10, 'dueAt': DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch});
    await until(() => b.tasks['mine']!.any((t) => t.title == title), 'B thấy việc mới giao (qua WebSocket)');
    expect(bn.shown.any((s) => s.contains(title)), isTrue, reason: 'B được báo có việc mới');
    final task = b.tasks['mine']!.firstWhere((t) => t.title == title);
    await b.taskWork(task.id, progress: 50);
    await b.taskSubmit(task.id, 'xong rồi anh');
    await a.loadTasks('review');
    expect(a.tasks['review']!.any((t) => t.id == task.id), isTrue, reason: 'A có việc chờ duyệt');
    await a.taskReview(task.id, 'good', 'tốt');
    await until(() => b.tasks['mine']!.firstWhere((t) => t.id == task.id).status == 'done', 'B thấy việc đã xong');
    expect(b.tasks['mine']!.firstWhere((t) => t.id == task.id).score, 12);

    a.dispose();
    await b.logout();
    expect(b.phase, Phase.signedOut);
  }, skip: server == null ? 'đặt NEO_SERVER để chạy' : false, timeout: const Timeout(Duration(minutes: 2)));
}
