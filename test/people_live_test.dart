// Chạy với máy chủ thử (bật chấm công + lương để thử đủ thẻ):
// NEO_SERVER=http://127.0.0.1:4006 flutter test test/people_live_test.dart
// Tài khoản mẫu (mật khẩu matkhau123): huy (chủ tịch, quản trị), tranthithuha (nhân viên phòng 3).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neobusiness/api.dart';
import 'package:neobusiness/notify.dart';
import 'package:neobusiness/store.dart';
import 'package:neobusiness/theme.dart';
import 'package:neobusiness/ui/people.dart';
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

const pw = 'matkhau123';

Future<Store> signIn(SharedPreferences prefs, String email) async {
  await prefs.remove('session'); // mỗi Store giữ phiên riêng trong bộ nhớ
  final s = Store(Api(prefs), notifier: _SilentNotifier());
  await s.login(email, pw);
  expect(s.phase, Phase.ready, reason: 'đăng nhập $email');
  await until(() => s.live, '$email nối WebSocket');
  return s;
}

/// Tài khoản cá nhân mới (chưa thuộc công ty nào), như người nhận link mời.
Future<Api> personal(SharedPreferences prefs, String name) async {
  await prefs.remove('session');
  final a = Api(prefs);
  await a.post('/api/signup', {'accountType': 'personal', 'name': name, 'email': 'p${DateTime.now().microsecondsSinceEpoch}@neo.test', 'password': pw});
  return a;
}

Future<Map> get(Store s, String p) async => await s.api.get(p) as Map;

void main() {
  final server = Platform.environment['NEO_SERVER'];

  test('CSV giống web: ngoặc kép, nhân đôi dấu ", CRLF', () {
    expect(
      hrCsvText([
        ['a', 'b "c"'],
        [1, null],
      ]),
      '"a","b ""c"""\r\n"1",""',
    );
  });

  test(
    'Nhân sự: hồ sơ, quyền, link mời, duyệt / từ chối người xin vào, ca làm, lương',
    () async {
      HttpOverrides.global = null;
      SharedPreferences.setMockInitialValues({'server': server!});
      final prefs = await SharedPreferences.getInstance();
      final h = await signIn(prefs, 'huy@neo.test'); // quản trị viên
      final e = await signIn(prefs, 'tranthithuha@neo.test'); // nhân viên thường

      // hồ sơ: quản trị xem và sửa, nhân viên bị chặn như web
      final prof = await get(h, '/api/hr/profiles');
      final p = (prof['profiles'] as List).cast<Map>().firstWhere((x) => x['userId'] == e.myId);
      final phone = '09${DateTime.now().millisecondsSinceEpoch % 100000000}';
      await h.api.post('/api/hr/profiles/${e.myId}', {...p.cast<String, dynamic>(), 'phone': phone, 'birthday': '1995-03-14', 'contractType': 'fixed', 'contractEnd': '2027-06-30'});
      final p2 = ((await get(h, '/api/hr/profiles'))['profiles'] as List).cast<Map>().firstWhere((x) => x['userId'] == e.myId);
      expect(p2['phone'], phone);
      expect(p2['birthday'], '1995-03-14');
      expect(p2['contractType'], 'fixed');
      for (final path in ['/api/hr/profiles', '/api/hr/joins', '/api/hr/invites', '/api/hr/shifts', '/api/hr/payroll']) {
        await expectLater(e.api.get(path), throwsA(isA<ApiError>().having((x) => x.status, 'status', 403)), reason: 'nhân viên không xem được $path');
      }
      await expectLater(e.api.post('/api/hr/profiles/${e.myId}', {'phone': '1'}), throwsA(isA<ApiError>().having((x) => x.status, 'status', 403)));

      // link mời -> người ngoài xin vào -> quản trị thấy ngay (WebSocket) -> nhận vào phòng 3
      final events = <Map>[];
      final sub = h.events.listen(events.add);
      final inv = (await h.api.post('/api/hr/invites', {'label': 'thử app', 'deptId': 3, 'days': 7}) as Map)['invite'] as Map;
      expect(inv['active'], true);
      final a = await personal(prefs, 'Ứng Viên Link');
      await a.post('/api/join/${inv['code']}', {'note': 'em xin vào'});
      await until(() => events.any((m) => m['type'] == 'join-requests'), 'quản trị nhận sự kiện join-requests');
      var joins = await get(h, '/api/hr/joins');
      final r = (joins['pending'] as List).cast<Map>().firstWhere((x) => (x['user'] as Map)['name'] == 'Ứng Viên Link');
      expect(r['deptId'], 3, reason: 'gợi ý phòng ban từ link mời');
      expect(r['note'], 'em xin vào');
      await h.api.post('/api/hr/joins/${r['id']}/approve', {'deptId': 3, 'position': 'nhan_vien'});
      final st = await a.get('/api/state') as Map;
      expect((st['companies'] as List), isNotEmpty, reason: 'người được nhận đã vào công ty');
      // người thứ hai: từ chối kèm lý do
      final b = await personal(prefs, 'Ứng Viên Từ Chối');
      await b.post('/api/join/${inv['code']}', {});
      joins = await get(h, '/api/hr/joins');
      final r2 = (joins['pending'] as List).cast<Map>().firstWhere((x) => (x['user'] as Map)['name'] == 'Ứng Viên Từ Chối');
      await h.api.post('/api/hr/joins/${r2['id']}/reject', {'note': 'chưa phù hợp'});
      final mine = ((await b.get('/api/me/joins') as Map)['requests'] as List).cast<Map>().first;
      expect(mine['status'], 'rejected');
      expect(mine['decideNote'], 'chưa phù hợp');
      await h.api.post('/api/hr/invites/${inv['id']}/disable');
      final invs = ((await get(h, '/api/hr/invites'))['invites'] as List).cast<Map>().firstWhere((x) => x['id'] == inv['id']);
      expect(invs['active'], false);
      await sub.cancel();

      // ca làm (khi bật chấm công) và lương (khi bật tiền)
      if (h.features['attendance'] != false) {
        final name = 'Ca thử ${DateTime.now().millisecondsSinceEpoch % 100000}';
        await h.api.post('/api/hr/shifts', {'name': name, 'start': '06:00', 'end': '14:00', 'color': '#2F6BFF'});
        var sh = await get(h, '/api/hr/shifts');
        final x = (sh['shifts'] as List).cast<Map>().firstWhere((y) => y['name'] == name);
        await h.api.post('/api/hr/shifts/assign', {
          'userIds': [e.myId],
          'shiftId': x['id'],
        });
        sh = await get(h, '/api/hr/shifts');
        expect((sh['members'] as List).cast<Map>().firstWhere((m) => m['userId'] == e.myId)['shiftId'], x['id']);
        await h.api.post('/api/hr/shifts', {'delete': x['id']});
        sh = await get(h, '/api/hr/shifts');
        expect((sh['members'] as List).cast<Map>().firstWhere((m) => m['userId'] == e.myId)['shiftId'], isNull);
      }
      if (h.features['money'] != false) {
        await h.api.post('/api/hr/payroll/salary', {'userId': e.myId, 'base': '12.000.000', 'allowance': '500.000', 'deduct': '', 'otRate': '1.5'});
        final pay = await get(h, '/api/hr/payroll');
        final row = (pay['rows'] as List).cast<Map>().firstWhere((x) => x['userId'] == e.myId);
        expect(row['base'], 12000000);
        expect(row['allowance'], 500000);
        expect(row['set'], true);
      }
      h.dispose();
      e.dispose();
    },
    skip: server == null ? 'đặt NEO_SERVER để chạy' : false,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  // Dựng giao diện thật ở cỡ máy tính và điện thoại, bấm qua mọi thẻ: không lỗi bố cục, không tràn.
  testWidgets(
    'giao diện Nhân sự: máy tính và điện thoại, mọi thẻ, hộp sửa hồ sơ',
    (tester) async {
      HttpOverrides.global = null;
      SharedPreferences.setMockInitialValues({'server': server!});
      final prefs = await SharedPreferences.getInstance();
      final s = (await tester.runAsync(() => signIn(prefs, 'huy@neo.test')))!;
      Future<void> settle() async {
        for (var i = 0; i < 8; i++) {
          await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      for (final size in [const Size(1400, 900), const Size(390, 844)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.dark),
            home: Scaffold(body: PeoplePage(s, key: UniqueKey())),
          ),
        );
        await settle();
        expect(find.text('Nhân sự'), findsOneWidget);
        for (final l in ['Chờ duyệt', 'Link mời', 'Tuyển dụng', 'Hồ sơ', 'Ca làm', 'Lương']) {
          final f = find.descendant(of: find.byType(InkWell), matching: find.text(l));
          if (f.evaluate().isEmpty) continue;
          await tester.tap(f.first);
          await settle();
          final ex = tester.takeException();
          if (ex != null) debugPrint('XX $size $l ${ex is FlutterError ? ex.diagnostics.map((d) => d.toString()).join('\n') : ex}');
          expect(ex, isNull, reason: '$size $l');
          if (l == 'Link mời') expect(find.text('Tạo link mời'), findsOneWidget);
          if (l == 'Hồ sơ') {
            expect(find.textContaining('Hồ sơ nhân viên ·'), findsOneWidget);
            await tester.ensureVisible(find.text('Sửa').first);
            await tester.tap(find.text('Sửa').first);
            await settle();
            expect(find.text('Lưu hồ sơ'), findsOneWidget);
            expect(find.text('Số sổ BHXH'), findsOneWidget);
            await tester.tap(find.byTooltip('Đóng').last); // hộp kiểu web: đóng bằng nút x
            await settle();
          }
          if (l == 'Lương') expect(find.text('Tổng thực nhận'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 30)); // hết hẹn giờ thông báo nhỏ và giữ kết nối HTTP
      s.dispose();
      tester.view.reset();
    },
    skip: server == null,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
