// Chạy với máy chủ thử (có bật chấm công thì thử cả chấm công):
// NEO_SERVER=http://127.0.0.1:4002 flutter test test/requests_live_test.dart
// Tài khoản mẫu (mật khẩu matkhau123): phamanhtuan (nhân viên phòng 4), leminhkhoi (phó phòng 4), tranthithuha (nhân viên phòng 3), huy (chủ tịch, quản trị).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neobusiness/api.dart';
import 'package:neobusiness/notify.dart';
import 'package:neobusiness/store.dart';
import 'package:neobusiness/theme.dart';
import 'package:neobusiness/ui/requests.dart';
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

const pw = 'matkhau123';

Future<(Store, _SilentNotifier)> signIn(SharedPreferences prefs, String email) async {
  await prefs.remove('session'); // mỗi Store giữ phiên riêng trong bộ nhớ
  final n = _SilentNotifier();
  final s = Store(Api(prefs), notifier: n);
  await s.login(email, pw);
  expect(s.phase, Phase.ready, reason: 'đăng nhập $email');
  await until(() => s.live, '$email nối WebSocket');
  return (s, n);
}

Future<List<Map>> inbox(Store s) async => ((await s.api.get('/api/requests?box=approve') as Map)['requests'] as List).cast<Map>();
Future<Map> attMe(Store s) async => await s.api.get('/api/att/me') as Map;

void main() {
  final server = Platform.environment['NEO_SERVER'];
  final skip = server == null ? 'đặt NEO_SERVER để chạy' : false;

  test('hàm ngày, tiền, mô tả đơn giống web', () {
    expect(thousands(2500000), '2.500.000');
    expect(vnd(1000), '1.000 ₫');
    expect(shiftMonth('2026-12', 1), '2027-01');
    expect(shiftMonth('2026-01', -1), '2025-12');
    expect(fmtDay('2026-12-07'), 'T2 07/12');
    expect(monthName('2026-03'), 'Tháng 3/2026');
    expect(reqRange({'type': 'leave', 'from': '2026-12-07', 'to': '2026-12-07', 'half': 'am'}), 'T2 07/12 · buổi sáng');
    expect(reqRange({'type': 'remote', 'from': '2026-12-07', 'to': '2026-12-08', 'half': ''}), 'T2 07/12 → T3 08/12');
    expect(reqRange({'type': 'ot', 'from': '2026-12-07', 'to': '2026-12-07'}), 'T2 07/12');
    expect(reqDetail({'type': 'fix', 'timeIn': '08:00', 'timeOut': '', 'amount': 0}), 'vào 08:00');
    expect(reqDetail({'type': 'advance', 'amount': 2500000}), '2.500.000 ₫');
    expect(reqDetail({'type': 'leave', 'amount': 0, 'minutes': null, 'days': 0.5}), '0.5 ngày công');
  });

  test(
    'đơn từ: gửi, duyệt, từ chối, huỷ, báo thời gian thực; chấm công khi bật',
    () async {
      HttpOverrides.global = null; // testWidgets trong cùng tệp chặn mạng thật; bỏ chặn
      SharedPreferences.setMockInitialValues({'server': server!});
      final prefs = await SharedPreferences.getInstance();
      final (a, an) = await signIn(prefs, 'phamanhtuan@neo.test'); // nhân viên phòng 4
      final (b, _) = await signIn(prefs, 'leminhkhoi@neo.test'); // phó phòng 4: duyệt đơn phòng mình
      final (h, _) = await signIn(prefs, 'huy@neo.test'); // chủ tịch: duyệt mọi đơn
      final (t, tn) = await signIn(prefs, 'tranthithuha@neo.test'); // nhân viên phòng 3 (không có trưởng phòng)
      watchRequests(a);
      watchRequests(a); // gọi lại không nhân đôi thông báo
      watchRequests(t);
      final bEvents = <Map>[];
      final aEvents = <Map>[];
      final subs = [b.events.listen(bEvents.add), a.events.listen(aEvents.add)];
      final stamp = DateTime.now().millisecondsSinceEpoch;

      // 1. A gửi đơn tạm ứng; B thấy ngay (sự kiện "requests") và trong hộp Duyệt đơn
      final r1 = ((await a.api.post('/api/requests', {'type': 'advance', 'from': vnDay(), 'amount': 2500000, 'reason': 'Tạm ứng thử $stamp'}) as Map)['request'] as Map);
      expect(r1['status'], 'pending');
      expect(r1['amount'], 2500000);
      await until(() => bEvents.any((e) => e['type'] == 'requests' && e['id'] == r1['id'] && e['typeName'] == 'Tạm ứng'), 'B nhận sự kiện đơn mới');
      expect((await inbox(b)).any((r) => r['id'] == r1['id'] && r['status'] == 'pending'), isTrue, reason: 'B có đơn chờ duyệt');
      expect(((await attMe(b))['pending'] as int) > 0, isTrue);
      expect((await attMe(a))['requests'].any((r) => r['id'] == r1['id']), isTrue, reason: 'A thấy đơn của mình');

      // thiếu lý do, sai số tiền: máy chủ báo lỗi tiếng Việt
      await expectLater(
        a.api.post('/api/requests', {'type': 'advance', 'from': vnDay(), 'amount': 5, 'reason': 'abc'}),
        throwsA(isA<ApiError>().having((e) => e.message, 'message', contains('số tiền'))),
      );
      await expectLater(a.api.post('/api/requests', {'type': 'payment', 'from': vnDay(), 'amount': 5000, 'reason': ''}), throwsA(isA<ApiError>().having((e) => e.message, 'message', 'Ghi lý do')));

      // 2. B duyệt; A nhận "request-decided" và thông báo hệ thống
      await b.api.post('/api/requests/${r1['id']}/decide', {'approve': true, 'note': ''});
      await until(() => aEvents.any((e) => e['type'] == 'request-decided' && e['id'] == r1['id'] && e['approve'] == true), 'A nhận kết quả duyệt');
      await until(() => an.shown.where((x) => x.startsWith('Đơn Tạm ứng đã được duyệt|Lê Minh Khôi')).length == 1, 'A được báo đúng một thông báo');
      final mine = ((await attMe(a))['requests'] as List).firstWhere((r) => r['id'] == r1['id']);
      expect(mine['status'], 'approved');
      expect(mine['approverId'], b.myId);
      await expectLater(b.api.post('/api/requests/${r1['id']}/decide', {'approve': true}), throwsA(isA<ApiError>().having((e) => e.status, 'status', 409)));

      // 3. T (phòng 3) xin nghỉ phép; B không duyệt được, chủ tịch từ chối kèm lý do; T được báo
      final day = () {
        var d = DateTime.now().toUtc().add(const Duration(hours: 7, days: 3));
        while (d.weekday > 5) {
          d = d.add(const Duration(days: 1));
        }
        return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      }();
      final r2 = ((await t.api.post('/api/requests', {'type': 'leave', 'from': day, 'to': day, 'half': 'pm', 'reason': 'Việc gia đình $stamp'}) as Map)['request'] as Map);
      expect(r2['days'], 0.5);
      expect(reqRange(r2), endsWith('buổi chiều'));
      expect((await inbox(b)).any((r) => r['id'] == r2['id']), isFalse, reason: 'phó phòng 4 không thấy đơn phòng 3');
      await expectLater(b.api.post('/api/requests/${r2['id']}/decide', {'approve': true}), throwsA(isA<ApiError>().having((e) => e.status, 'status', 404)));
      expect((await inbox(h)).any((r) => r['id'] == r2['id']), isTrue, reason: 'chủ tịch thấy đơn');
      await expectLater(
        h.api.post('/api/requests/${r2['id']}/decide', {'approve': false, 'note': ''}),
        throwsA(isA<ApiError>().having((e) => e.message, 'message', 'Ghi lý do từ chối để người làm đơn biết')),
      );
      await h.api.post('/api/requests/${r2['id']}/decide', {'approve': false, 'note': 'Tuần này đang gấp dự án'});
      await until(() => tn.shown.any((x) => x == 'Đơn Nghỉ phép bị từ chối|Nguyễn Quốc Huy: Tuần này đang gấp dự án'), 'T được báo đơn bị từ chối');
      expect(((await attMe(t))['requests'] as List).firstWhere((r) => r['id'] == r2['id'])['decideNote'], 'Tuần này đang gấp dự án');

      // 4. A gửi rồi huỷ đơn làm từ xa; đơn đã xử lý thì không huỷ được
      final r3 = ((await a.api.post('/api/requests', {'type': 'remote', 'from': day, 'to': day, 'reason': 'Làm ở nhà $stamp'}) as Map)['request'] as Map);
      await a.api.post('/api/requests/${r3['id']}/cancel');
      expect(((await attMe(a))['requests'] as List).firstWhere((r) => r['id'] == r3['id'])['status'], 'cancelled');
      await expectLater(a.api.post('/api/requests/${r3['id']}/cancel'), throwsA(isA<ApiError>().having((e) => e.message, 'message', contains('không huỷ được'))));
      await expectLater(a.api.post('/api/requests/${r1['id']}/cancel'), throwsA(isA<ApiError>()));

      // 5. chấm công (khi công tắc nền tảng bật): A chấm, B (phó phòng) nhận sự kiện "att", bảng công có bản ghi
      if (a.features['attendance'] == true) {
        final p = await a.api.post('/api/att/punch', {}).catchError((Object e) => e is ApiError && e.status == 429 ? {'message': 'Đã chấm công (vừa chấm)'} : throw e) as Map;
        expect(p['message'], startsWith('Đã chấm công'));
        final me = await attMe(a);
        expect(me['today'], isNotNull);
        expect(me['today']['inHm'], isNotEmpty);
        if (p['record'] != null) await until(() => bEvents.any((e) => e['type'] == 'att' && e['userId'] == a.myId), 'phó phòng nhận sự kiện chấm công');
        final board = await h.api.get('/api/att/board?month=${vnDay().substring(0, 7)}') as Map;
        expect((board['records'] as List).any((r) => r['userId'] == a.myId && r['day'] == vnDay()), isTrue, reason: 'bảng công có bản ghi hôm nay');
        expect((board['users'] as List).any((u) => u['id'] == h.myId), isFalse, reason: 'Ban lãnh đạo không có trên bảng công');
        await expectLater(h.api.post('/api/att/punch', {}), throwsA(isA<ApiError>().having((e) => e.message, 'message', 'Ban lãnh đạo không phải chấm công.')));
        // mã QR sai khi công ty chưa bật QR
        await expectLater(a.api.post('/api/att/punch', {'code': '123456'}), throwsA(isA<ApiError>().having((e) => e.message, 'message', contains('mã QR'))));
      } else {
        await expectLater(a.api.post('/api/att/punch', {}), throwsA(isA<ApiError>().having((e) => e.status, 'status', 403)));
        await expectLater(a.api.post('/api/requests', {'type': 'late', 'from': vnDay(), 'minutes': 30, 'reason': 'Kẹt xe'}), throwsA(isA<ApiError>()));
      }

      for (final x in subs) {
        await x.cancel();
      }
      for (final s in [a, b, h, t]) {
        s.dispose();
      }
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  // Dựng giao diện thật với dữ liệu máy chủ ở cỡ máy tính và điện thoại: không lỗi bố cục, không tràn ngang.
  testWidgets(
    'giao diện Đơn từ / Chấm công: máy tính và điện thoại, mọi thẻ',
    (tester) async {
      HttpOverrides.global = null; // cho phép gọi máy chủ thật trong testWidgets
      SharedPreferences.setMockInitialValues({'server': server!});
      final prefs = await SharedPreferences.getInstance();
      final accounts = ['huy@neo.test', 'leminhkhoi@neo.test', 'phamanhtuan@neo.test'];
      for (final email in accounts) {
        final s = (await tester.runAsync(() => signIn(prefs, email)))!.$1;
        for (final size in [const Size(1400, 900), const Size(390, 844)]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          await tester.pumpWidget(
            MaterialApp(
              theme: buildTheme(Brightness.dark),
              home: Scaffold(body: RequestsPage(s, key: UniqueKey())),
            ),
          );
          Future<void> settle() async {
            for (var i = 0; i < 8; i++) {
              await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
              await tester.pump(const Duration(milliseconds: 50));
            }
          }

          await settle();
          final labels = ['Của tôi', 'Đơn từ', 'Đơn của tôi', 'Duyệt đơn', 'Bảng công', 'Cài đặt'];
          for (final l in labels) {
            final f = find.descendant(of: find.byType(InkWell), matching: find.text(l));
            if (f.evaluate().isEmpty) continue;
            await tester.tap(f.first);
            await settle();
            expect(tester.takeException(), isNull, reason: '$email $size thẻ $l');
            if (l == 'Đơn từ' || l == 'Đơn của tôi') {
              await tester.tap(find.text('Nghỉ phép').first);
              await settle();
              expect(find.text('Gửi đơn'), findsOneWidget);
              await tester.tap(find.text('Tạm ứng').first);
              await settle();
              expect(find.text('Số tiền (đồng)'), findsOneWidget);
            }
          }
          expect(tester.takeException(), isNull);
        }
        await tester.pumpWidget(const SizedBox());
        s.dispose();
      }
      tester.view.reset();
      await tester.pump(const Duration(seconds: 16)); // hết hạn giữ kết nối HTTP (bộ đếm giờ giả của testWidgets)
    },
    skip: server == null,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
