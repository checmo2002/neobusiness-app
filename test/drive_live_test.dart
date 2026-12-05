// Kho file với máy chủ thử (dữ liệu mẫu neo.test):
// NEO_SERVER=http://127.0.0.1:4003 flutter test test/drive_live_test.dart
// Tuỳ chọn: NEO_EMAIL / NEO_EMAIL2 (mặc định huy@neo.test quản trị, phamanhtuan@neo.test nhân viên Kinh doanh), NEO_PW (matkhau123).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neobusiness/api.dart';
import 'package:neobusiness/notify.dart';
import 'package:neobusiness/store.dart';
import 'package:neobusiness/theme.dart';
import 'package:neobusiness/ui/drive.dart';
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
  fail('máy chủ lẽ ra phải từ chối');
}

void main() {
  final env = Platform.environment;
  final server = env['NEO_SERVER'];
  final pw = env['NEO_PW'] ?? 'matkhau123';
  final skip = server == null ? 'đặt NEO_SERVER để chạy' : false;
  setUp(() => HttpOverrides.global = null); // test widget mặc định chặn mạng (mọi yêu cầu trả 400); ở đây cần máy chủ thật

  Future<(Store, Store)> twoUsers() async {
    SharedPreferences.setMockInitialValues({'server': server!});
    final prefs = await SharedPreferences.getInstance();
    final a = Store(Api(prefs), notifier: _SilentNotifier());
    await a.login(env['NEO_EMAIL'] ?? 'huy@neo.test', pw);
    await prefs.remove('session'); // người thứ hai giữ phiên riêng
    final b = Store(Api(prefs), notifier: _SilentNotifier());
    await b.login(env['NEO_EMAIL2'] ?? 'phamanhtuan@neo.test', pw);
    await until(() => a.live && b.live, 'cả hai nối WebSocket');
    return (a, b);
  }

  test('định dạng dung lượng như web', () {
    expect(driveGB(2199023255552), '2 TB');
    expect(driveGB(1610612736), '1.5 GB');
    expect(driveGB(1073741824), '1 GB');
    expect(driveSize(512), '512 B');
    expect(driveSize(2048), '2 KB');
    expect(driveSize(3 * 1048576 + 400000), '3.4 MB');
  });

  test(
    'kho file: kho, thư mục, tải lên, đổi tên, chuyển, xoá, quyền, sự kiện drive',
    () async {
      final (a, b) = await twoUsers();
      final events = <Map<String, dynamic>>[];
      final sub = a.events.where((m) => m['type'] == 'drive').listen(events.add);

      // các kho: B (nhân viên) chỉ thấy kho chung, phòng mình, kho cá nhân
      final rb = await b.api.get('/api/drive/roots') as Map;
      final scopes = (rb['roots'] as List).map((r) => r['scope']).toList();
      final dept = 'dp:${b.me['deptId']}';
      expect(scopes, containsAll(['co:${b.company['id']}', dept, 'me:${b.myId}']));
      expect((rb['usage'] as Map)['quota'], greaterThan(0));
      final ra = await a.api.get('/api/drive/roots') as Map;
      final other = (ra['roots'] as List).map((r) => r['scope'] as String).firstWhere((s) => s.startsWith('dp:') && s != dept);
      expect(scopes, isNot(contains(other)));
      expect((await denied(b.api.get('/api/drive?scope=$other'))).message, 'Bạn không xem được kho này');

      // B tạo thư mục -> A (đang mở cùng kho) nhận sự kiện drive
      final ts = DateTime.now().millisecondsSinceEpoch;
      final folder = (await b.api.post('/api/drive/folders', {'scope': dept, 'parentId': null, 'name': 'Hợp đồng $ts'}) as Map)['folder'] as Map;
      await until(() => events.any((e) => e['scope'] == dept), 'A nhận sự kiện drive khi B tạo thư mục');
      expect((await denied(b.api.post('/api/drive/folders', {'scope': dept, 'parentId': null, 'name': 'Hợp đồng $ts'}))).message, 'Đã có thư mục tên này');

      // B tải tệp vào thư mục, có tiến độ
      final progress = <double>[];
      final bytes = utf8.encode('báo giá thử ' * 20000); // ~260 KB để có nhiều mẩu
      final up = await uploadDriveFile(b.api, dept, folder['id'] as int, 'bao gia.txt', bytes, progress.add);
      expect(up['name'], 'bao gia.txt');
      expect(progress.length, greaterThan(2));
      expect(progress.last, 1.0);
      var list = await b.api.get('/api/drive?scope=$dept&folder=${folder['id']}') as Map;
      expect((list['files'] as List).single['id'], up['id']);
      expect((list['crumbs'] as List).single['name'], 'Hợp đồng $ts');
      expect(list['write'], true);
      expect(list['manage'], false);

      // đổi tên: A thấy qua sự kiện + tải lại
      events.clear();
      await b.api.post('/api/drive/files/${up['id']}/rename', {'name': 'bao-gia-2026.txt'});
      await until(() => events.isNotEmpty, 'A nhận sự kiện drive khi B đổi tên');
      final seen = await a.api.get('/api/drive?scope=$dept&folder=${folder['id']}') as Map;
      expect((seen['files'] as List).single['name'], 'bao-gia-2026.txt');

      // quyền: B không sửa được tệp của A, không xoá được thư mục có tệp của A
      final hers = await uploadDriveFile(a.api, dept, folder['id'] as int, 'cua-quan-ly.txt', utf8.encode('x'));
      expect((await denied(b.api.post('/api/drive/files/${hers['id']}/rename', {'name': 'y.txt'}))).message, 'Chỉ người tải lên hoặc người quản lý kho làm được');
      expect((await denied(b.api.post('/api/drive/folders/${folder['id']}/delete'))).message, 'Thư mục có tệp của người khác. Chỉ người quản lý kho xoá được.');
      expect((await denied(uploadDriveFile(b.api, other, null, 'z.txt', utf8.encode('z')))).message, 'Bạn không tải tệp lên chỗ này được');

      // chuyển tệp ra thư mục gốc, tìm kiếm toàn kho
      await b.api.post('/api/drive/files/${up['id']}/move', {'folderId': null});
      list = await b.api.get('/api/drive?scope=$dept') as Map;
      expect((list['files'] as List).any((f) => f['id'] == up['id']), isTrue);
      expect((list['allFolders'] as List).any((f) => f['id'] == folder['id']), isTrue);
      final found = await b.api.get('/api/drive?scope=$dept&q=${Uri.encodeQueryComponent('bao gia 2026')}') as Map;
      expect(found['searching'], true);

      // xoá tệp của mình; quản lý (A) xoá thư mục kèm tệp bên trong
      await b.api.post('/api/drive/files/${up['id']}/delete');
      final del = await a.api.post('/api/drive/folders/${folder['id']}/delete') as Map;
      expect(del['files'], 1);
      list = await b.api.get('/api/drive?scope=$dept') as Map;
      expect((list['files'] as List).any((f) => f['id'] == up['id']), isFalse);
      expect((list['folders'] as List).any((f) => f['id'] == folder['id']), isFalse);

      await sub.cancel();
      a.dispose();
      b.dispose();
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  // Vẽ trang thật trên máy tính và điện thoại: không tràn, có kho, thư mục, nút, tự cập nhật theo sự kiện drive.
  for (final size in [const Size(1280, 800), const Size(800, 700), const Size(390, 800)]) {
    testWidgets('DrivePage vẽ được ở ${size.width.toInt()}px', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final (a, b) = (await tester.runAsync(twoUsers))!;
      final dept = 'dp:${b.me['deptId']}';
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(body: DrivePage(b)),
        ),
      );
      // mạng thật chạy ngoài đồng hồ giả: mỗi vòng chờ thật rồi vẽ lại, đủ cho chuỗi roots -> danh sách
      Future<void> settle() async {
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
          await tester.pump();
        }
      }

      await settle();
      expect(find.text('Kho file'), findsOneWidget);
      expect(find.text('Tải lên'), findsOneWidget);
      expect(find.text('Thư mục mới'), findsOneWidget);
      expect(find.textContaining('Kho chung'), findsOneWidget);
      if (size.width >= 760) {
        expect(find.text('Tệp đã gửi trong chat'), findsOneWidget);
        expect(find.textContaining('dùng chung cả công ty'), findsOneWidget);
      }

      // người khác tạo thư mục -> trang tự hiện
      final name = 'Thư mục ${size.width.toInt()} ${DateTime.now().millisecondsSinceEpoch}';
      final f = (await tester.runAsync(() => a.api.post('/api/drive/folders', {'scope': dept, 'name': name})))! as Map;
      await settle();
      expect(find.text(name), findsOneWidget);

      // vào thư mục: có đường dẫn
      await tester.tap(find.text(name));
      await settle();
      expect(find.text(name), findsWidgets);
      expect(find.text('Thư mục trống. Kéo thả tệp vào đây hoặc bấm Tải lên.'), findsOneWidget);

      await tester.runAsync(() => a.api.post('/api/drive/folders/${(f['folder'] as Map)['id']}/delete'));
      await settle(); // để lần tải lại do sự kiện drive chạy xong
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 30)); // hết hẹn giờ giữ kết nối HTTP
      a.dispose();
      b.dispose();
    }, skip: server == null);
  }
}
