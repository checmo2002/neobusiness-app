// Hợp đồng, Thu chi, Dashboard Chủ tịch với máy chủ thử (bật featMoney):
// NEO_SERVER=http://127.0.0.1:4007 flutter test test/biz_live_test.dart
// Tài khoản (mật khẩu matkhau123): huy (chủ tịch, quản trị, gói Cao cấp), nguyenduy (trưởng phòng AI), tranthithuha (nhân viên).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neobusiness/api.dart';
import 'package:neobusiness/notify.dart';
import 'package:neobusiness/store.dart';
import 'package:neobusiness/theme.dart';
import 'package:neobusiness/ui/cash.dart';
import 'package:neobusiness/ui/contracts.dart';
import 'package:neobusiness/ui/daily_kit.dart' show ModalBody;
import 'package:neobusiness/ui/dashboard.dart';
import 'package:neobusiness/ui/requests.dart' show vnDay;
import 'package:shared_preferences/shared_preferences.dart';

class _SilentNotifier extends Notifier {
  @override
  Future<void> init() async {}
  @override
  Future<void> show(String title, String body, String key) async {}
}

Future<Store> signIn(String email) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove('session'); // mỗi Store giữ phiên riêng trong bộ nhớ
  final s = Store(Api(prefs), notifier: _SilentNotifier());
  await s.login(email, 'matkhau123');
  expect(s.phase, Phase.ready, reason: 'đăng nhập $email');
  return s;
}

Future<int?> status(Future<dynamic> f) async {
  try {
    await f;
    return 200;
  } on ApiError catch (e) {
    return e.status;
  }
}

void main() {
  final server = Platform.environment['NEO_SERVER'];
  final skip = server == null ? 'đặt NEO_SERVER để chạy' : false;
  setUp(() => SharedPreferences.setMockInitialValues({'server': server ?? ''}));

  test('số tiền gọn, cuối tháng, bước lưới biểu đồ giống web', () {
    expect(vndShort(1250000000), '1.25 tỷ');
    expect(vndShort(25000000000), '25 tỷ');
    expect(vndShort(250000000), '250 tr');
    expect(vndShort(12500000), '12.5 tr');
    expect(vndShort(30000), '30k');
    expect(vndShort(-5000000), '−5 tr');
    expect(vndShort(0), '0');
    expect(monthEnd('2026-02'), '2026-02-28');
    expect(monthEnd('2026-12'), '2026-12-31');
    final v = moneyFormatter.formatEditUpdate(TextEditingValue.empty, const TextEditingValue(text: '250000a000'));
    expect(v.text, '250.000.000');
  });

  test(
    'hợp đồng, sổ thu chi, dashboard: đúng quyền như web',
    () async {
      HttpOverrides.global = null;
      final h = await signIn('huy@neo.test');
      final d = await signIn('nguyenduy@neo.test');
      final t = await signIn('tranthithuha@neo.test');
      final stamp = DateTime.now().millisecondsSinceEpoch;

      // quyền hiện mục trên cột trái (giống MORE_VIEWS của web)
      expect(h.me['canContracts'], isTrue);
      expect(canDash(h), isTrue);
      expect(h.features['money'], isTrue, reason: 'bật featMoney trong bản sao dữ liệu thử');
      expect([d.me['canContracts'], canDash(d), t.me['canContracts'], canDash(t)], [false, false, false, false]);
      expect(await status(d.api.get('/api/contracts')), 403);
      expect(await status(t.api.get('/api/dashboard')), 403);
      expect(await status(t.api.get('/api/cash')), 403);
      expect(await status(d.api.post('/api/cash', {'day': vnDay(), 'kind': 'in', 'amount': '1000'})), 403);

      // hợp đồng: tạo bản thảo, sửa sang Đã ký (tự có ngày ký), ghi thu, xoá khoản thu
      final c =
          ((await h.api.post('/api/contracts', {
                'customer': 'Khách thử $stamp',
                'contact': '0900',
                'title': 'Phần mềm',
                'value': '250.000.000',
                'status': 'draft',
                'ownerId': h.myId,
                'signedAt': '',
                'startDay': '',
                'endDay': '',
                'note': '',
              })) as Map)['contract']
              as Map;
      expect(c['code'], startsWith('HĐ-'));
      expect([c['value'], c['status'], c['signedAt']], [250000000, 'draft', null]);
      final id = c['id'] as int;
      final e =
          ((await h.api.post('/api/contracts/$id', {
                'customer': 'Khách thử $stamp',
                'contact': '0900',
                'title': 'Phần mềm bản 2',
                'value': '300.000.000',
                'status': 'signed',
                'ownerId': h.myId,
                'signedAt': '',
                'startDay': vnDay(),
                'endDay': '',
                'note': 'ghi chú',
              })) as Map)['contract']
              as Map;
      expect([e['status'], e['value'], e['title'], e['signedAt'], e['startDay']], ['signed', 300000000, 'Phần mềm bản 2', vnDay(), vnDay()]);
      expect(contractStatus[e['status']]!.$1, 'Đã ký');
      await h.api.post('/api/contracts/$id/payments', {'amount': '100.000.000', 'day': vnDay(), 'note': 'Đợt 1'});
      var det = await h.api.get('/api/contracts/$id') as Map;
      expect((det['contract'] as Map)['paid'], 100000000);
      final pay = ((det['payments'] as List).single as Map);
      final list = ((await h.api.get('/api/contracts') as Map)['contracts'] as List).cast<Map>();
      expect(list.any((x) => x['id'] == id && x['paid'] == 100000000), isTrue);

      // khoản thu hợp đồng vào sổ thu chi, không xoá được ở sổ
      final month = vnDay().substring(0, 7);
      var rows = ((await h.api.get('/api/cash?from=$month-01&to=${monthEnd(month)}') as Map)['rows'] as List).cast<Map>();
      final fromCt = rows.firstWhere((r) => r['source'] == 'contract' && '${r['reason']}'.contains('Khách thử $stamp'));
      expect(await status(h.api.post('/api/cash/${fromCt['id']}/delete')), 400);

      // dashboard của chủ tịch có doanh số, còn phải thu, dòng tiền tháng này
      final dash = await h.api.get('/api/dashboard?year=${vnDay().substring(0, 4)}') as Map;
      expect(dash['locked'], isNull);
      expect(dash['signedValue'] as num, greaterThanOrEqualTo(300000000));
      expect(dash['receivable'] as num, greaterThanOrEqualTo(200000000));
      expect(((dash['cash'] as List)[int.parse(month.substring(5)) - 1] as Map)['in'] as num, greaterThanOrEqualTo(100000000));
      expect((dash['features'] as Map)['money'], isTrue);

      await h.api.post('/api/contracts/payments/${pay['id']}/delete');
      det = await h.api.get('/api/contracts/$id') as Map;
      expect((det['contract'] as Map)['paid'], 0);

      // sổ thu chi: ghi tay, thấy trong tháng, xoá
      final r = ((await h.api.post('/api/cash', {'amount': '1.234.000', 'day': vnDay(), 'category': 'Văn phòng phẩm', 'reason': 'Giấy in $stamp', 'project': '', 'kind': 'out'})) as Map)['row'] as Map;
      expect([r['amount'], r['kind'], r['source']], [1234000, 'out', 'manual']);
      rows = ((await h.api.get('/api/cash?from=$month-01&to=${monthEnd(month)}') as Map)['rows'] as List).cast<Map>();
      expect(rows.any((x) => x['id'] == r['id']), isTrue);
      await h.api.post('/api/cash/${r['id']}/delete');
      rows = ((await h.api.get('/api/cash?from=$month-01&to=${monthEnd(month)}') as Map)['rows'] as List).cast<Map>();
      expect(rows.any((x) => x['id'] == r['id']), isFalse);

      // nhập CSV: xem trước không ghi, nhập thật, hoàn tác cả lần nhập
      final csv = utf8.encode(
        '﻿Ngày,Thu/Chi,Số tiền,Hạng mục,Lý do,Dự án\r\n01/11/2026,Thu,250000000,Doanh thu,Khách A $stamp,Sao Mai\r\n05/11/2026,Chi,30000000,Thuê văn phòng,Tiền thuê,\r\nsai,Thu,x,,,\r\n',
      );
      final p = await h.api.upload('/api/cash/import?name=thu-$stamp.csv&dry=1', csv) as Map;
      expect([p['count'], (p['totals'] as Map)['in'], (p['totals'] as Map)['out'], (p['errors'] as List).length], [2, 250000000, 30000000, 1]);
      var year = await h.api.get('/api/cash?from=2026-01-01&to=2026-12-31') as Map;
      expect((year['rows'] as List).any((x) => '${(x as Map)['reason']}' == 'Khách A $stamp'), isFalse, reason: 'xem trước không ghi');
      final imp = await h.api.upload('/api/cash/import?name=thu-$stamp.csv', csv) as Map;
      expect(imp['count'], 2);
      year = await h.api.get('/api/cash?from=2026-01-01&to=2026-12-31') as Map;
      final batch = ((year['batches'] as List).cast<Map>()).firstWhere((b) => b['name'] == 'thu-$stamp.csv');
      expect((year['rows'] as List).where((x) => (x as Map)['batchId'] == batch['id']).length, 2);
      await h.api.post('/api/cash/batches/${batch['id']}/delete');
      year = await h.api.get('/api/cash?from=2026-01-01&to=2026-12-31') as Map;
      expect((year['rows'] as List).any((x) => (x as Map)['batchId'] == batch['id']), isFalse);

      await h.api.post('/api/contracts/$id', {'status': 'cancelled'}); // để không làm lệch số liệu lần chạy sau
      for (final s in [h, d, t]) {
        s.dispose();
      }
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  // Vẽ ba trang thật trên máy tính và điện thoại: không tràn, đủ số liệu, nhân viên bị chặn như web.
  for (final size in [const Size(1280, 860), const Size(800, 760), const Size(390, 820)]) {
    testWidgets('Hợp đồng, Thu chi, Dashboard vẽ được ở ${size.width.toInt()}px', (tester) async {
      HttpOverrides.global = null;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final h = (await tester.runAsync(() => signIn('huy@neo.test')))!;
      final t = (await tester.runAsync(() => signIn('tranthithuha@neo.test')))!;
      // có số liệu để biểu đồ, thanh hạng mục, dự án, khoản lớn đều có cột
      final made = [
        for (final (k, a, cat) in [('in', '52.000.000', 'Doanh thu dịch vụ'), ('out', '21.500.000', 'Thuê văn phòng')])
          (((await tester.runAsync(() => h.api.post('/api/cash', {'day': vnDay(), 'kind': k, 'amount': a, 'category': cat, 'reason': 'Thử giao diện', 'project': 'Dự án thử'})))! as Map)['row']
              as Map)['id'],
      ];
      Future<void> settle() async {
        for (var i = 0; i < 5; i++) {
          await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
          await tester.pump();
        }
      }

      Future<void> show(Widget w) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.dark),
            home: Scaffold(body: w),
          ),
        );
        await settle();
        expect(tester.takeException(), isNull, reason: '${w.runtimeType} ${size.width}');
      }

      await show(ContractsPage(h, key: UniqueKey()));
      expect(find.text('Hợp đồng bán hàng'), findsOneWidget);
      expect(find.text('Còn phải thu'), findsOneWidget);
      expect(find.text('Đã ký'), findsWidgets);
      await tester.tap(find.text('Hợp đồng mới'));
      await settle();
      expect(find.text('Tạo hợp đồng'), findsOneWidget);
      expect(find.text('Ngày ký'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Đóng'));
      await settle();
      // mở một hợp đồng có sẵn: có phần tiền đã thu
      await tester.ensureVisible(find.textContaining('Khách thử').first);
      await tester.pump();
      await tester.tap(find.textContaining('Khách thử').first);
      await settle();
      expect(find.textContaining('TIỀN ĐÃ THU'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Ghi thu'),
        200,
        scrollable: find.descendant(of: find.byType(ModalBody), matching: find.byType(Scrollable)).first,
      );
      expect(find.text('Ghi thu'), findsOneWidget);
      expect(tester.takeException(), isNull);
      Navigator.of(tester.element(find.byType(ModalBody))).pop();
      await settle();

      await show(CashPage(h, key: UniqueKey()));
      expect(find.text('Ghi một khoản'), findsOneWidget);
      expect(find.text('Số dư đến cuối tháng'), findsOneWidget);
      expect(find.textContaining('Các khoản trong tháng'), findsOneWidget);
      expect(find.text('−21.500.000 ₫'), findsWidgets);

      await show(DashboardPage(h, key: UniqueKey()));
      expect(find.text('Dashboard Chủ tịch'), findsOneWidget);
      expect(find.text('Doanh số hợp đồng ký theo tháng'), findsOneWidget);
      expect(find.textContaining('Dòng tiền theo tháng'), findsOneWidget);
      expect(find.text('Thuê văn phòng'), findsWidgets);
      await tester.scrollUntilVisible(find.text('Hiệu suất phòng ban'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.text('Kinh doanh'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(find.text('Dòng tiền và nhập Excel'), -300, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(find.text('Dòng tiền và nhập Excel'));
      await tester.tap(find.text('Dòng tiền và nhập Excel'));
      await settle();
      expect(find.text('Nhập từ Excel'), findsOneWidget);
      expect(find.textContaining('Sổ thu chi năm'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // năm chọn ở tab Tổng quan (web: drawCash dùng DB.year)
      await tester.ensureVisible(find.text('Tổng quan'));
      await tester.tap(find.text('Tổng quan'));
      await settle();
      await tester.tap(find.byTooltip('Năm trước'));
      await settle();
      await tester.ensureVisible(find.text('Dòng tiền và nhập Excel'));
      await tester.tap(find.text('Dòng tiền và nhập Excel'));
      await settle();
      expect(find.textContaining('Sổ thu chi năm ${int.parse(vnDay().substring(0, 4)) - 1}'), findsOneWidget);

      for (final id in made) {
        await tester.runAsync(() => h.api.post('/api/cash/$id/delete'));
      }
      await show(DashboardPage(t, key: UniqueKey()));
      expect(find.text('Dashboard dành cho Ban lãnh đạo'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 30)); // hết hẹn giờ giữ kết nối HTTP
      h.dispose();
      t.dispose();
    }, skip: server != null ? false : true);
  }
}
