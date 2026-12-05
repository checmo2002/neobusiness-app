// Chạy với máy chủ thử:
// NEO_SERVER=http://127.0.0.1:4008 flutter test test/admin_live_test.dart
// Tài khoản mẫu (mật khẩu matkhau123): huy (chủ tịch, quản trị), nguyenduy (trưởng phòng), tranthithuha (nhân viên).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neobusiness/api.dart';
import 'package:neobusiness/notify.dart';
import 'package:neobusiness/store.dart';
import 'package:neobusiness/theme.dart';
import 'package:neobusiness/ui/admin.dart';
import 'package:neobusiness/ui/company_settings.dart';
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

Future<Store> signIn(SharedPreferences prefs, String email) async {
  await prefs.remove('session'); // mỗi Store giữ phiên riêng trong bộ nhớ
  final s = Store(Api(prefs), notifier: _SilentNotifier());
  await s.login(email, 'matkhau123');
  expect(s.phase, Phase.ready, reason: 'đăng nhập $email');
  await until(() => s.live, '$email nối WebSocket');
  return s;
}

Future<int> denied(Future<dynamic> f) async {
  try {
    await f;
  } on ApiError catch (e) {
    return e.status;
  }
  return 200;
}

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final server = Platform.environment['NEO_SERVER'];

  test(
    'Quản trị + Cài đặt công ty: thành viên, link mời, phòng ban và kênh, Neox, hồ sơ công ty, banner, nhóm riêng tư, quyền',
    () async {
      HttpOverrides.global = null;
      SharedPreferences.setMockInitialValues({'server': server!});
      final prefs = await SharedPreferences.getInstance();
      final h = await signIn(prefs, 'huy@neo.test');
      final e = await signIn(prefs, 'tranthithuha@neo.test');
      final d = await signIn(prefs, 'nguyenduy@neo.test');
      var refreshes = 0;
      final sub = e.events.listen((m) => m['type'] == 'refresh' ? refreshes++ : null);
      Future<void> refreshed(String what) async {
        final from = refreshes;
        await until(() => refreshes > from, 'nhân viên nhận "refresh" sau: $what');
      }

      final stamp = DateTime.now().millisecondsSinceEpoch % 1000000;
      final lead = h.departments.firstWhere((x) => x['kind'] == 'leadership');
      expect(fitPosition(h, lead['id'], 'nhan_vien'), 'thanh_vien_bld');
      expect(fitPosition(h, lead['id'], 'chu_tich'), 'chu_tich');

      // ---- thành viên: đổi chức vụ rồi phòng ban của trưởng phòng, người khác thấy ngay
      Future<Map> userRow(int id) async => ((await h.api.get('/api/admin/users') as Map)['users'] as List).cast<Map>().firstWhere((u) => u['id'] == id);
      final before = await userRow(d.myId);
      final body = {'deptId': before['deptId'], 'position': 'pho_phong', 'isAdmin': false, 'isHr': before['isHr'], 'disabled': false};
      var wait = refreshed('đổi chức vụ');
      await h.api.post('/api/admin/users/${d.myId}/update', body);
      await wait;
      expect((await userRow(d.myId))['position'], 'pho_phong');
      final other = h.departments.firstWhere((x) => x['kind'] != 'leadership' && x['id'] != before['deptId']);
      wait = refreshed('đổi phòng ban');
      await h.api.post('/api/admin/users/${d.myId}/update', {...body, 'deptId': other['id'], 'position': fitPosition(h, other['id'], 'pho_phong')});
      await wait;
      await until(() => e.users[d.myId]?.deptId == other['id'], 'nhân viên thấy người đổi phòng');
      expect(await denied(h.api.post('/api/admin/users/${d.myId}/update', {...body, 'deptId': lead['id'], 'position': 'nhan_vien'})), 400, reason: 'chức vụ sai loại phòng');
      expect(await denied(h.api.post('/api/admin/users/${h.myId}/update', {'deptId': lead['id'], 'position': 'chu_tich', 'isAdmin': false})), 400, reason: 'không tự bỏ quyền quản trị');
      await h.api.post('/api/admin/users/${d.myId}/update', {...body, 'position': before['position']}); // trả lại như cũ

      // ---- link mời (Nhân sự → Link mời, nút ở trang Quản trị dẫn tới đó)
      final inv = (await h.api.post('/api/hr/invites', {'label': 'Thử quản trị $stamp', 'days': 7}) as Map)['invite'] as Map;
      expect(inv['code'], isNotEmpty);
      await h.api.post('/api/hr/invites/${inv['id']}/disable');

      // ---- phòng ban mới + kênh chat + phòng họp, rồi đổi tên phòng (máy chủ không có lệnh đổi tên kênh)
      final dn = 'Phòng thử $stamp';
      wait = refreshed('tạo phòng ban');
      final dep = await h.api.post('/api/admin/departments', {'name': dn, 'kind': 'normal'}) as Map;
      await wait;
      await h.loadBootstrap();
      expect(h.departments.any((x) => x['id'] == dep['id']), isTrue);
      wait = refreshed('tạo kênh');
      await h.api.post('/api/admin/channels', {'name': 'Dự án $stamp', 'kind': 'text', 'deptId': dep['id'], 'topic': 'Kênh thử'});
      await wait;
      await h.api.post('/api/admin/channels', {'name': 'họp $stamp', 'kind': 'meeting', 'deptId': dep['id'], 'topic': ''});
      await h.loadBootstrap();
      final ch = h.channels.firstWhere((c) => c.name == 'dự-án-$stamp');
      expect((ch.deptId, ch.topic, ch.kind), (dep['id'], 'Kênh thử', 'text'));
      expect(h.channels.firstWhere((c) => c.name == 'họp-$stamp').isVoice, isTrue, reason: 'phòng họp là kênh thoại');
      expect(await denied(h.api.post('/api/admin/channels', {'name': 'Dự án $stamp', 'deptId': dep['id']})), 409);
      wait = refreshed('đổi tên phòng ban');
      await h.api.post('/api/departments/${dep['id']}/profile', {'name': '$dn (mới)', 'icon': 'rocket', 'color': deptColors[2]});
      await wait;
      await until(() => e.departments.any((x) => x['id'] == dep['id'] && x['name'] == '$dn (mới)' && x['icon'] == 'rocket'), 'nhân viên thấy tên phòng mới');

      // ---- Neox
      final neox = (await h.api.get('/api/company/neox') as Map)['conf'] as Map;
      await h.api.post('/api/company/neox', {'playbook': 'Quy trình thử $stamp', 'brief': 7, 'remind': false});
      final saved = (await h.api.get('/api/company/neox') as Map)['conf'] as Map;
      expect((saved['playbook'], saved['brief'], saved['remind']), ('Quy trình thử $stamp', 7, false));
      await h.api.post('/api/company/neox', {'playbook': neox['playbook'], 'brief': neox['brief'], 'remind': neox['remind']});

      // ---- hồ sơ công ty + banner Trang chủ có liên kết
      final desc0 = h.company['description'];
      wait = refreshed('sửa hồ sơ công ty');
      await h.api.post('/api/company/profile', {'description': 'Mô tả thử $stamp', 'accent': deptColors[0]});
      await wait;
      await until(() => e.company['description'] == 'Mô tả thử $stamp' && e.company['accent'] == deptColors[0], 'nhân viên thấy mô tả mới');
      final url = (await h.api.upload('/api/upload', _png) as Map)['url'] as String;
      await h.api.post('/api/company/profile', {
        'slides': [
          {'img': url, 'link': ''},
        ],
      });
      await h.loadBootstrap();
      final slides = (h.company['slides'] as List).cast<Map<String, dynamic>>();
      wait = refreshed('sửa liên kết banner');
      await h.api.post('/api/company/profile', {
        'slides': [
          {...slides.first, 'link': 'https://neo.test/khuyen-mai'},
        ],
      });
      await wait;
      await until(() => ((e.company['slides'] as List).firstOrNull as Map?)?['link'] == 'https://neo.test/khuyen-mai', 'nhân viên thấy liên kết banner');
      expect(
        await denied(
          h.api.post('/api/company/profile', {
            'slides': [
              {...slides.first, 'link': 'khong-phai-link'},
            ],
          }),
        ),
        400,
      );
      await h.api.post('/api/company/profile', {'description': desc0, 'accent': '', 'slides': []});

      // ---- nhóm riêng tư: tạo, nhân viên thấy, sửa, rời, xoá; quyền khẩn cấp
      final tr = await h.api.post('/api/teams', {
        'name': 'Nhóm thử $stamp',
        'description': '',
        'icon': 'rocket',
        'color': teamColors[1],
        'members': [e.myId],
      }) as Map;
      final tid = (tr['team'] as Map)['id'];
      await until(() => teamsOf(e).any((t) => t['id'] == tid), 'nhân viên thấy nhóm mới');
      await h.api.post('/api/teams/$tid', {'name': 'Nhóm thử $stamp b', 'icon': 'flag', 'color': teamColors[2]});
      await until(() => teamsOf(e).any((t) => t['id'] == tid && t['name'] == 'Nhóm thử $stamp b'), 'nhân viên thấy tên nhóm mới');
      expect(canEmergencyOf(h), isTrue);
      expect(canEmergencyOf(d), isFalse);
      expect(await denied(d.api.get('/api/admin/teams')), 403);
      await e.api.post('/api/teams/$tid/leave');
      expect(await denied(h.api.post('/api/teams/$tid/delete', {'confirm': 'sai'})), 400);
      await h.api.post('/api/teams/$tid/delete', {'confirm': 'Nhóm thử $stamp b'});

      // ---- nhân viên thường bị chặn như web
      for (final f in [
        e.api.get('/api/admin/users'),
        e.api.get('/api/admin/audit'),
        e.api.get('/api/company/neox'),
        e.api.post('/api/company/profile', {'description': 'x'}),
        e.api.post('/api/admin/channels', {'name': 'x'}),
        e.api.post('/api/admin/departments', {'name': 'x'}),
        e.api.post('/api/admin/users/${e.myId}/update', {'isAdmin': true}),
        e.api.post('/api/departments/${dep['id']}/profile', {'icon': 'star'}),
      ]) {
        expect(await denied(f), 403);
      }
      expect(e.departments.where((x) => x['canManage'] == true), isEmpty, reason: 'nhân viên không có Cài đặt công ty');

      // nhật ký có các việc vừa làm
      final audit = ((await h.api.get('/api/admin/audit') as Map)['entries'] as List).cast<Map>().map((a) => a['action']).toSet();
      expect(audit, containsAll(['user-update', 'dept-create', 'channel-create', 'company-profile', 'dept-profile']));

      await sub.cancel();
      h.dispose();
      d.dispose();
      e.dispose();
    },
    skip: server == null ? 'đặt NEO_SERVER để chạy' : false,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  // Dựng giao diện thật ở cỡ máy tính và điện thoại: không lỗi bố cục, không tràn.
  testWidgets(
    'giao diện Quản trị, Cài đặt công ty, hộp nhóm riêng tư: máy tính và điện thoại',
    (tester) async {
      HttpOverrides.global = null;
      SharedPreferences.setMockInitialValues({'server': server!});
      final prefs = await SharedPreferences.getInstance();
      final s = (await tester.runAsync(() => signIn(prefs, 'huy@neo.test')))!;
      final e = (await tester.runAsync(() => signIn(prefs, 'nguyenduy@neo.test')))!;
      final tname = 'Nhóm giao diện ${DateTime.now().millisecondsSinceEpoch % 100000}';
      final tid = (await tester.runAsync(() async {
        final r = await s.api.post('/api/teams', {
          'name': tname,
          'icon': 'star',
          'color': teamColors[3],
          'members': [e.myId],
        }) as Map;
        await s.loadBootstrap();
        return (r['team'] as Map)['id'] as int;
      }))!;
      Future<void> settle() async {
        for (var i = 0; i < 8; i++) {
          await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 150)));
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      // kéo ở mép trái (vùng đệm của trang) để không trúng ô nhập nhiều dòng có cuộn riêng
      Future<void> scrollTo(Finder f) async {
        for (var i = 0; i < 80 && f.evaluate().isEmpty; i++) {
          await tester.dragFrom(const Offset(4, 500), const Offset(0, -300));
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.ensureVisible(f.first);
        await tester.pump();
      }

      void noError(String what) {
        final ex = tester.takeException();
        if (ex != null) debugPrint('XX $what ${ex is FlutterError ? ex.diagnostics.map((d) => d.toString()).join('\n') : ex}');
        expect(ex, isNull, reason: what);
      }

      for (final size in [const Size(1400, 900), const Size(390, 844)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.dark),
            home: Scaffold(body: AdminPage(s, key: UniqueKey())),
          ),
        );
        await settle();
        noError('Quản trị $size');
        expect(find.text('Quản trị'), findsWidgets); // tiêu đề trang + cột "Quản trị" của bảng thành viên
        expect(find.text('Neox · trợ lý điều hành AI'), findsOneWidget);
        await scrollTo(find.textContaining('Thành viên ('));
        expect(find.text('Cấp lại mật khẩu'), findsWidgets);
        await scrollTo(find.text('Tạo phòng ban'));
        await scrollTo(find.text('Nhật ký hoạt động'));
        noError('Quản trị cuộn $size');

        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light),
            home: Scaffold(body: CompanySettingsPage(s, key: UniqueKey())),
          ),
        );
        await settle();
        noError('Cài đặt công ty $size');
        expect(find.text('Lưu thông tin công ty'), findsOneWidget);
        await scrollTo(find.text('Lưu phòng ban'));
        noError('Cài đặt công ty cuộn $size');

        // trưởng phòng: chỉ phần phòng ban của mình
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.dark),
            home: Scaffold(body: CompanySettingsPage(e, key: UniqueKey())),
          ),
        );
        await settle();
        expect(find.text('Lưu thông tin công ty'), findsNothing);
        expect(find.text('Lưu phòng ban'), findsOneWidget);
        expect(find.text('Tên phòng ban'), findsNothing, reason: 'chỉ quản trị đổi tên phòng');
        noError('Cài đặt phòng ban $size');

        // hộp tạo nhóm và danh sách nhóm (khẩn cấp)
        late BuildContext ctx;
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.dark),
            home: Scaffold(
              body: Builder(
                builder: (c) {
                  ctx = c;
                  return const SizedBox.expand();
                },
              ),
            ),
          ),
        );
        showTeamDialog(ctx, s);
        await settle();
        expect(find.text('Tạo nhóm riêng tư'), findsOneWidget);
        expect(find.text('Mời thành viên'), findsOneWidget);
        noError('Tạo nhóm $size');
        await tester.ensureVisible(find.text('Huỷ'));
        await tester.tap(find.text('Huỷ'));
        await settle();
        showAllTeamsDialog(ctx, s);
        await settle();
        expect(find.textContaining('Nhóm riêng tư trong'), findsOneWidget);
        noError('Mọi nhóm $size');
        await tester.tap(find.byTooltip('Đóng').last);
        await settle();
        showTeamDialog(ctx, s, teamId: tid);
        await settle();
        expect(find.text('THÀNH VIÊN · 2'), findsOneWidget);
        expect(find.text('Giao trưởng nhóm'), findsOneWidget);
        expect(find.text('Xoá nhóm'), findsOneWidget);
        noError('Cài đặt nhóm $size');
        await tester.tap(find.byTooltip('Đóng').last);
        await settle();
      }
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() => s.api.post('/api/teams/$tid/delete', {'confirm': tname}));
      await tester.pump(const Duration(seconds: 30));
      s.dispose();
      e.dispose();
      tester.view.reset();
    },
    skip: server == null,
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
