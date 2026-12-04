// Thử mục Lịch với máy chủ thật:
// NEO_SERVER=http://127.0.0.1:4001 flutter test test/calendar_live_test.dart
// Cần các tài khoản mẫu (mật khẩu matkhau123): huy@neo.test (quản trị), nguyenduy@neo.test (trưởng phòng), tranthithuha@neo.test (nhân viên).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:neobusiness/api.dart';
import 'package:neobusiness/notify.dart';
import 'package:neobusiness/store.dart';
import 'package:neobusiness/ui/calendar.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SilentNotifier extends Notifier {
  @override
  Future<void> init() async {}
  @override
  Future<void> show(String title, String body, String key) async {}
}

Future<void> until(bool Function() ok, String what) async {
  for (var i = 0; i < 60 && !ok(); i++) {
    await Future.delayed(const Duration(milliseconds: 100));
  }
  expect(ok(), isTrue, reason: what);
}

Future<ApiError> denied(Future<dynamic> f) async {
  try {
    await f;
  } on ApiError catch (e) {
    return e;
  }
  fail('máy chủ phải từ chối');
}

void main() {
  test('vnDay theo giờ Việt Nam', () {
    expect(vnDay(DateTime.utc(2026, 12, 4, 17, 30)), '2026-12-05');
    expect(vnDay(DateTime.utc(2026, 12, 4, 16, 59)), '2026-12-04');
  });

  test('sự kiện nhiều ngày nằm trên từng ngày của nó', () {
    final e = CalEvent({'id': 1, 'kind': 'meeting', 'startAt': DateTime(2026, 3, 30, 9).millisecondsSinceEpoch, 'endAt': DateTime(2026, 4, 1, 10).millisecondsSinceEpoch, 'allDay': false});
    expect([for (var d = 29; d <= 33; d++) e.on(DateTime(2026, 3, d))], [false, true, true, true, false]);
    expect(e.time, '09:00–10:00');
  });

  final server = Platform.environment['NEO_SERVER'];
  test('lịch và kế hoạch: quyền, thêm / sửa / xoá, thời gian thực', () async {
    SharedPreferences.setMockInitialValues({'server': server!});
    final prefs = await SharedPreferences.getInstance();
    Future<Store> who(String email) async {
      await prefs.remove('session'); // mỗi Api giữ phiên riêng trong bộ nhớ
      final s = Store(Api(prefs), notifier: _SilentNotifier());
      await s.login(email, 'matkhau123');
      expect(s.phase, Phase.ready);
      await until(() => s.live, '$email nối WebSocket');
      return s;
    }

    final a = await who('huy@neo.test'), d = await who('nguyenduy@neo.test'), b = await who('tranthithuha@neo.test');
    Future<Map> cal(Store s) async => await s.api.get('/api/calendar?from=${DateTime.now().subtract(const Duration(days: 40)).millisecondsSinceEpoch}&to=${DateTime.now().add(const Duration(days: 60)).millisecondsSinceEpoch}') as Map;
    final dDept = d.me['deptId'] as int, bDept = b.me['deptId'] as int;

    // phạm vi được tạo: giống canPlan của máy chủ
    expect(scopeChoices(a), [null, ...a.departments.map((x) => x['id'])]);
    expect(scopeChoices(d), [dDept]);
    expect(scopeChoices(b), isEmpty);
    expect((await cal(a))['canCreate'], anyOf(true, 1)); // quản trị viên: máy chủ trả 1
    expect((await cal(b))['canCreate'], isFalse);

    // A thêm lịch toàn công ty, B nhận sự kiện 'calendar' qua WebSocket và thấy lịch (không sửa được)
    final bGot = <String>[];
    final sub = b.events.listen((m) => bGot.add('${m['type']}'));
    final t0 = DateTime.now().add(const Duration(days: 1));
    final title = 'Họp thử ${DateTime.now().millisecondsSinceEpoch}';
    final ev = ((await a.api.post('/api/events', {
      'title': title, 'kind': 'meeting', 'deptId': null, 'allDay': false, //
      'startAt': t0.millisecondsSinceEpoch, 'endAt': t0.add(const Duration(hours: 1)).millisecondsSinceEpoch, 'location': 'Phòng họp tầng 3', 'description': 'ghi chú',
    }) as Map)['event'] as Map);
    expect(ev['canEdit'], isTrue);
    await until(() => bGot.contains('calendar'), 'B nhận sự kiện lịch thời gian thực');
    final seen = ((await cal(b))['events'] as List).map((e) => CalEvent((e as Map).cast())).firstWhere((e) => e.id == ev['id']);
    expect(seen.title, title);
    expect(seen.canEdit, isFalse);
    expect(seen.location, 'Phòng họp tầng 3');

    // nhân viên bị từ chối: thêm, sửa, xoá
    expect((await denied(b.api.post('/api/events', {'title': 'x', 'deptId': bDept, 'startAt': t0.millisecondsSinceEpoch, 'endAt': t0.millisecondsSinceEpoch}))).status, 403);
    expect((await denied(b.api.post('/api/events/${ev['id']}', {'title': 'sửa trộm'}))).message, 'Bạn không sửa được sự kiện này');
    expect((await denied(b.api.post('/api/events/${ev['id']}/delete'))).status, 403);

    // A sửa (cả ngày, loại đào tạo), B thấy bản mới
    bGot.clear();
    await a.api.post('/api/events/${ev['id']}', {'title': '$title (sửa)', 'kind': 'training', 'deptId': null, 'allDay': true, 'startAt': dayOnly(t0).millisecondsSinceEpoch, 'endAt': dayOnly(t0).add(const Duration(days: 1)).millisecondsSinceEpoch - 1, 'location': '', 'description': ''});
    await until(() => bGot.contains('calendar'), 'B nhận sự kiện sửa lịch');
    final edited = ((await cal(b))['events'] as List).map((e) => CalEvent((e as Map).cast())).firstWhere((e) => e.id == ev['id']);
    expect(edited.title, '$title (sửa)');
    expect(edited.kind, 'training');
    expect(edited.time, 'Cả ngày');

    // trưởng phòng: tạo lịch cho phòng mình được, toàn công ty thì không; người phòng khác không thấy
    expect((await denied(d.api.post('/api/events', {'title': 'x', 'deptId': null, 'startAt': t0.millisecondsSinceEpoch, 'endAt': t0.millisecondsSinceEpoch}))).message, contains('toàn công ty'));
    final dEv = ((await d.api.post('/api/events', {'title': 'Họp phòng $title', 'kind': 'meeting', 'deptId': dDept, 'startAt': t0.millisecondsSinceEpoch, 'endAt': t0.millisecondsSinceEpoch}) as Map)['event'] as Map);
    if (dDept != bDept) expect(((await cal(b))['events'] as List).any((e) => e['id'] == dEv['id']), isFalse);
    expect(((await cal(a))['events'] as List).firstWhere((e) => e['id'] == dEv['id'])['canEdit'], isTrue);

    // kế hoạch cho phòng của B, giao B phụ trách: B chỉ cập nhật trạng thái + tiến độ
    final pl = ((await a.api.post('/api/plans', {
      'title': 'Kế hoạch $title', 'deptId': bDept, 'ownerId': b.myId, 'startDate': dayOnly(DateTime.now()).millisecondsSinceEpoch, //
      'dueDate': DateTime.now().add(const Duration(days: 10)).millisecondsSinceEpoch, 'description': 'mô tả', 'status': 'todo', 'progress': 0,
    }) as Map)['plan'] as Map);
    final bp = ((await cal(b))['plans'] as List).map((p) => CalPlan((p as Map).cast())).firstWhere((p) => p.id == pl['id']);
    expect((bp.canEdit, bp.canProgress), (false, true));
    await b.api.post('/api/plans/${pl['id']}', {'status': 'doing', 'progress': 45});
    final bp2 = ((await cal(a))['plans'] as List).map((p) => CalPlan((p as Map).cast())).firstWhere((p) => p.id == pl['id']);
    expect((bp2.status, bp2.progress), ('doing', 45));
    expect((await denied(b.api.post('/api/plans/${pl['id']}', {'title': 'đổi tên', 'status': 'doing'}))).status, 403);
    expect((await denied(b.api.post('/api/plans/${pl['id']}/delete'))).status, 403);
    await b.api.post('/api/plans/${pl['id']}', {'status': 'done', 'progress': 10});
    expect(((await cal(a))['plans'] as List).firstWhere((p) => p['id'] == pl['id'])['progress'], 100, reason: 'xong thì 100%');
    // người không phải phụ trách thì chỉ xem
    if (dDept != bDept) expect((await denied(d.api.post('/api/plans/${pl['id']}', {'progress': 1}))).status, anyOf(403, 404));

    // dọn
    await a.api.post('/api/plans/${pl['id']}/delete');
    await a.api.post('/api/events/${ev['id']}/delete');
    await d.api.post('/api/events/${dEv['id']}/delete');
    final after = await cal(a);
    expect((after['events'] as List).any((e) => e['id'] == ev['id'] || e['id'] == dEv['id']), isFalse);
    expect((after['plans'] as List).any((p) => p['id'] == pl['id']), isFalse);

    await sub.cancel();
    a.dispose();
    d.dispose();
    b.dispose();
  }, skip: server == null ? 'đặt NEO_SERVER để chạy' : false, timeout: const Timeout(Duration(minutes: 2)));
}
