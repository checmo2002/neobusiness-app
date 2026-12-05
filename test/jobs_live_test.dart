// Chạy với máy chủ thử đã bật Tìm việc (featJobs) và công ty đã xác minh (tin chỉ hiện với công ty đã xác minh):
// NEO_SERVER=http://127.0.0.1:4006 flutter test test/jobs_live_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neobusiness/api.dart';
import 'package:neobusiness/notify.dart';
import 'package:neobusiness/store.dart';
import 'package:neobusiness/theme.dart';
import 'package:neobusiness/ui/daily_kit.dart' show ModalBody;
import 'package:neobusiness/ui/jobs.dart';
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
  await prefs.remove('session');
  final s = Store(Api(prefs), notifier: _SilentNotifier());
  await s.login(email, pw);
  expect(s.phase, Phase.ready, reason: 'đăng nhập $email');
  await until(() => s.live, '$email nối WebSocket');
  return s;
}

/// Người tìm việc: tài khoản cá nhân, chưa thuộc công ty nào.
Future<Store> seeker(SharedPreferences prefs, String name) async {
  await prefs.remove('session');
  final s = Store(Api(prefs), notifier: _SilentNotifier());
  await s.api.post('/api/signup', {'accountType': 'personal', 'name': name, 'email': 'j${DateTime.now().microsecondsSinceEpoch}@neo.test', 'password': pw});
  await s.start();
  expect(s.phase, Phase.noCompany);
  return s;
}

Future<Map> jobs(Store s) async => await s.api.get('/api/jobs?kind=&q=') as Map;

void main() {
  final server = Platform.environment['NEO_SERVER'];

  test(
    'Tuyển dụng: đăng tin, quyền đăng, ứng tuyển, nhận / từ chối, đóng tin',
    () async {
      HttpOverrides.global = null;
      SharedPreferences.setMockInitialValues({'server': server!});
      final prefs = await SharedPreferences.getInstance();
      final h = await signIn(prefs, 'huy@neo.test'); // Ban lãnh đạo: đăng được
      final e = await signIn(prefs, 'tranthithuha@neo.test'); // nhân viên: không đăng được
      final d = await signIn(prefs, 'nguyenduy@neo.test'); // trưởng phòng (không phải Nhân sự / BLĐ): không đăng được
      expect((await jobs(h))['canPost'], true);
      for (final s in [e, d]) {
        expect((await jobs(s))['canPost'], false);
        await expectLater(s.api.get('/api/hr/jobs'), throwsA(isA<ApiError>().having((x) => x.status, 'status', 403)));
        await expectLater(s.api.post('/api/hr/jobs', {'title': 'x'}), throwsA(isA<ApiError>().having((x) => x.status, 'status', 403)));
      }

      final title = 'CTV thử ${DateTime.now().millisecondsSinceEpoch}';
      final id = (await h.api.post('/api/hr/jobs', {'title': title, 'kind': 'ctv', 'location': 'Từ xa', 'salary': 'Thoả thuận', 'description': 'Viết bài'}) as Map)['id'];
      await h.api.post('/api/hr/jobs/$id', {'title': title, 'kind': 'ctv', 'location': 'Hà Nội', 'salary': 'Thoả thuận', 'description': 'Viết bài'});

      // người tìm việc thấy tin, lọc theo loại / từ khoá, ứng tuyển; công ty nhận sự kiện ngay
      final events = <Map>[];
      final sub = h.events.listen(events.add);
      final a = await seeker(prefs, 'Người Tìm Việc');
      final seen = ((await jobs(a))['jobs'] as List).cast<Map>().firstWhere((j) => j['id'] == id);
      expect(seen['location'], 'Hà Nội');
      expect(((await a.api.get('/api/jobs?kind=fulltime&q=') as Map)['jobs'] as List).any((j) => (j as Map)['id'] == id), isFalse);
      expect(((await a.api.get('/api/jobs?kind=ctv&q=${Uri.encodeQueryComponent(title)}') as Map)['jobs'] as List).single['id'], id);
      await a.api.post('/api/jobs/$id/apply', {'note': 'Em có 2 năm kinh nghiệm', 'phone': '0900000000'});
      await until(() => events.any((m) => m['type'] == 'job-apply' && m['title'] == title), 'công ty nhận sự kiện job-apply');
      await expectLater(a.api.post('/api/jobs/$id/apply', {}), throwsA(isA<ApiError>().having((x) => x.status, 'status', 409)));
      await expectLater(e.api.post('/api/jobs/$id/apply', {}), throwsA(isA<ApiError>().having((x) => x.status, 'status', 400)), reason: 'người trong công ty không ứng tuyển');

      // công ty nhận ứng viên -> người tìm việc thấy "Được nhận", Nhân sự có yêu cầu chờ duyệt nguồn ứng tuyển
      final mine = ((await h.api.get('/api/hr/jobs') as Map)['jobs'] as List).cast<Map>().firstWhere((j) => j['id'] == id);
      final app = (mine['applicants'] as List).cast<Map>().single;
      expect(app['note'], 'Em có 2 năm kinh nghiệm');
      expect(app['status'], 'new');
      await h.api.post('/api/hr/applications/${app['id']}', {'status': 'accepted'});
      final my = ((await jobs(a))['myApps'] as List).cast<Map>().firstWhere((x) => x['jobId'] == id);
      expect(my['status'], 'accepted');
      final joins = ((await h.api.get('/api/hr/joins') as Map)['pending'] as List).cast<Map>();
      final r = joins.firstWhere((x) => (x['user'] as Map)['id'] == app['user']['id']);
      expect(r['source'], 'job');
      await h.api.post('/api/hr/joins/${r['id']}/reject', {'note': 'thử'}); // giữ công ty thử gọn

      // người thứ hai bị từ chối; đóng tin thì không còn trong danh sách
      final b = await seeker(prefs, 'Ứng Viên Hai');
      await b.api.post('/api/jobs/$id/apply', {'note': ''});
      final app2 = (((await h.api.get('/api/hr/jobs') as Map)['jobs'] as List).cast<Map>().firstWhere((j) => j['id'] == id)['applicants'] as List).cast<Map>().firstWhere((x) => x['status'] == 'new');
      await h.api.post('/api/hr/applications/${app2['id']}', {'status': 'rejected'});
      expect(((await jobs(b))['myApps'] as List).cast<Map>().single['status'], 'rejected');
      await h.api.post('/api/hr/jobs/$id', {'status': 'closed'});
      expect(((await jobs(a))['jobs'] as List).any((j) => (j as Map)['id'] == id), isFalse);
      await sub.cancel();
      for (final s in [h, e, d, a, b]) {
        s.dispose();
      }
    },
    skip: server == null ? 'đặt NEO_SERVER để chạy' : false,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  // Giao diện: người tìm việc ứng tuyển ngay trên trang; công ty thấy ứng viên ở thẻ tin của mình. Máy tính và điện thoại.
  testWidgets(
    'giao diện Tìm việc: ứng tuyển qua hộp chi tiết, thẻ tin của công ty',
    (tester) async {
      HttpOverrides.global = null;
      SharedPreferences.setMockInitialValues({'server': server!});
      final prefs = await SharedPreferences.getInstance();
      Future<void> settle() async {
        for (var i = 0; i < 8; i++) {
          await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      final h = (await tester.runAsync(() => signIn(prefs, 'huy@neo.test')))!;
      for (final size in [const Size(1400, 900), const Size(390, 844)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        final title = 'Thử giao diện ${size.width.toInt()} ${DateTime.now().millisecondsSinceEpoch}';
        final id = (await tester.runAsync(() => h.api.post('/api/hr/jobs', {'title': title, 'kind': 'parttime', 'location': 'Hà Nội', 'salary': '5 triệu'})))! as Map;
        final a = (await tester.runAsync(() => seeker(prefs, 'Ứng Viên Giao Diện')))!;

        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.dark),
            home: Scaffold(body: JobsPage(a, key: UniqueKey())),
          ),
        );
        await settle();
        expect(find.text('Việc đang tuyển'), findsOneWidget);
        expect(find.textContaining('Tin tuyển của'), findsNothing, reason: 'tài khoản cá nhân không đăng tin');
        await tester.ensureVisible(find.text(title));
        await tester.tap(find.text(title));
        await settle();
        await tester.enterText(find.descendant(of: find.byType(ModalBody), matching: find.byType(TextField)).first, 'Em làm được buổi tối $title');
        await tester.tap(find.text('Ứng tuyển'));
        await settle();
        expect(find.text('Đã gửi hồ sơ ứng tuyển'), findsOneWidget);
        expect(find.text('Đã gửi'), findsWidgets, reason: 'thẻ tin hiện trạng thái đã gửi');
        await tester.tap(find.textContaining('Đơn ứng tuyển của tôi'));
        await settle();
        expect(find.text(title), findsOneWidget);
        final ex = tester.takeException();
        if (ex != null) debugPrint('XX $size ${ex is FlutterError ? ex.diagnostics.map((d) => d.toString()).join('\n') : ex}');
        expect(ex, isNull);

        // công ty: thẻ tin của mình có ứng viên và nút Nhận / Từ chối
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.dark),
            home: Scaffold(body: JobsPage(h, key: UniqueKey())),
          ),
        );
        await settle();
        await tester.ensureVisible(find.textContaining('Tin tuyển của'));
        await tester.tap(find.textContaining('Tin tuyển của'));
        await settle();
        expect(find.text('Đăng tin'), findsOneWidget);
        await tester.ensureVisible(find.text('Em làm được buổi tối $title').first);
        expect(find.text('Nhận'), findsWidgets);
        await tester.tap(find.text('Đăng tin'));
        await settle();
        expect(find.text('Đăng tin tuyển dụng'), findsOneWidget);
        await tester.tap(find.byTooltip('Đóng').last); // hộp kiểu web: đóng bằng nút x
        await settle();
        expect(tester.takeException(), isNull, reason: '$size');
        await tester.runAsync(() => h.api.post('/api/hr/jobs/${id['id']}', {'status': 'closed'}));
        a.dispose();
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 30));
      h.dispose();
      tester.view.reset();
    },
    skip: server == null,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
