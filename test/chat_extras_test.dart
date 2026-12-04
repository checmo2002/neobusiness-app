// Kéo thả tệp, dán ảnh, cỡ chữ tin nhắn, phím tắt khung soạn, link mở app (deep link).
// Phần cần máy chủ: NEO_SERVER=http://127.0.0.1:4013 flutter test test/chat_extras_test.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neobusiness/api.dart';
import 'package:neobusiness/deeplink.dart';
import 'package:neobusiness/notify.dart';
import 'package:neobusiness/prefs.dart';
import 'package:neobusiness/store.dart';
import 'package:neobusiness/theme.dart';
import 'package:neobusiness/ui/chat.dart';
import 'package:neobusiness/ui/drive.dart';
import 'package:neobusiness/ui/login.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SilentNotifier extends Notifier {
  @override
  Future<void> init() async {}
  @override
  Future<void> show(String title, String body, String key) async {}
}

final server = Platform.environment['NEO_SERVER'];
final _token = 'r' * 43; // mã đặt lại mật khẩu giả (máy chủ báo hết hạn)

DropDoneDetails _drop(String name, List<int> bytes) => DropDoneDetails(
  files: [DropItemFile.fromData(Uint8List.fromList(bytes), path: '/khong-co/$name', length: bytes.length)],
  localPosition: Offset.zero,
  globalPosition: Offset.zero,
);

Future<Store> _login(String email) async {
  SharedPreferences.setMockInitialValues({'server': server!});
  final s = Store(Api(await SharedPreferences.getInstance()), notifier: _SilentNotifier());
  await s.login(email, 'matkhau123');
  return s;
}

/// Chờ việc mạng thật (ngoài đồng hồ giả của kiểm thử) cho tới khi [ok] đúng.
Future<void> _until(WidgetTester t, bool Function() ok, String what) async {
  for (var i = 0; i < 60; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
    await t.pump(const Duration(milliseconds: 50));
    if (ok()) return;
  }
  fail('quá lâu: $what');
}

/// Gỡ cây, chờ các yêu cầu mạng đang dở xong rồi cho hết hẹn giờ (kết nối giữ lại 15 giây).
Future<void> _end(WidgetTester t, Store s) async {
  await t.pumpWidget(const SizedBox());
  s.dispose();
  for (var i = 0; i < 3; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 500)));
    await t.pump(const Duration(minutes: 1));
  }
}

Future<void> _keys(WidgetTester t, List<LogicalKeyboardKey> held, LogicalKeyboardKey k) async {
  for (final h in held) {
    await t.sendKeyDownEvent(h);
  }
  await t.sendKeyEvent(k);
  for (final h in held.reversed) {
    await t.sendKeyUpEvent(h);
  }
  await t.pump();
}

void main() {
  test('đọc link mở app: https, neobusiness://, sai dạng', () {
    expect(parseDeepLink(Uri.parse('https://bexbusiness.xyz/join/Ab3dE9xy')), ('join', 'Ab3dE9xy'));
    expect(parseDeepLink(Uri.parse('https://bexbusiness.xyz/reset/$_token')), ('reset', _token));
    expect(parseDeepLink(Uri.parse('https://bexbusiness.xyz/ql/abcdEFGH12345678/')), ('ql', 'abcdEFGH12345678'));
    expect(parseDeepLink(Uri.parse('neobusiness://join/Ab3dE9xy')), ('join', 'Ab3dE9xy'));
    expect(parseDeepLink(Uri.parse('neobusiness:///ql/abcdEFGH12345678')), ('ql', 'abcdEFGH12345678'));
    expect(parseDeepLink(Uri.parse('https://bexbusiness.xyz/app')), isNull);
    expect(parseDeepLink(Uri.parse('https://bexbusiness.xyz/join/ab')), isNull, reason: 'mã quá ngắn');
    expect(parseDeepLink(Uri.parse('https://bexbusiness.xyz/join/a b<c>d')), isNull);
    expect(parseDeepLink(Uri.parse('ftp://bexbusiness.xyz/join/Ab3dE9xy')), isNull);
    expect(parseDeepLink(Uri.parse('https://bexbusiness.xyz/join/Ab3dE9xy/them')), isNull);
  });

  test('chưa đăng nhập: link chờ lúc khởi động, rồi tới trang đăng nhập; mã QR nhớ để duyệt sau', () async {
    SharedPreferences.setMockInitialValues({'server': 'http://127.0.0.1:9'});
    final s = Store(Api(await SharedPreferences.getInstance()), notifier: _SilentNotifier());
    final links = StreamController<Uri>();
    final dl = DeepLinks(s, nav: GlobalKey<NavigatorState>())..start(links.stream);
    linkRequest.value = null;
    expect(s.phase, Phase.loading);
    links.add(Uri.parse('https://bexbusiness.xyz/reset/$_token'));
    await Future<void>.delayed(Duration.zero);
    expect(linkRequest.value, isNull, reason: 'chưa biết đăng nhập hay chưa thì giữ lại');
    s.phase = Phase.signedOut;
    s.go('chat'); // báo đổi trạng thái
    await Future<void>.delayed(Duration.zero);
    expect(linkRequest.value, ('reset', _token));
    links.add(Uri.parse('neobusiness://ql/abcdEFGH12345678'));
    await Future<void>.delayed(Duration.zero);
    expect(linkRequest.value, ('ql', 'abcdEFGH12345678'));
    expect(dl.pendingQl, 'abcdEFGH12345678');
    linkRequest.value = null;
    links.add(Uri.parse('https://bexbusiness.xyz/privacy'));
    await Future<void>.delayed(Duration.zero);
    expect(linkRequest.value, isNull);
    dl.dispose();
    await links.close();
    s.dispose();
  });

  group('với máy chủ', () {
    setUp(() => HttpOverrides.global = null);

    testWidgets('trang đăng nhập mở màn đặt lại mật khẩu từ link', (t) async {
      SharedPreferences.setMockInitialValues({'server': server!});
      final s = Store(Api(await SharedPreferences.getInstance()), notifier: _SilentNotifier());
      s.phase = Phase.signedOut;
      linkRequest.value = ('reset', _token); // link đến trước khi trang hiện (mở app bằng link)
      await t.pumpWidget(MaterialApp(theme: buildTheme(Brightness.dark), home: LoginScreen(s)));
      await _until(t, () => find.text('Đường dẫn đã hết hạn').evaluate().isNotEmpty, 'màn đặt lại');
      expect(linkRequest.value, isNull);
      await _end(t, s);
    });

    testWidgets('đã đăng nhập: link QR hỏi xác nhận, link mời hỏi tham gia, link đặt lại mở màn đặt mật khẩu', (t) async {
      t.view.physicalSize = const Size(1200, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final s = (await t.runAsync(() => _login('huy@neo.test')))!;
      expect(s.phase, Phase.ready);
      final nav = GlobalKey<NavigatorState>();
      final dl = DeepLinks(s, nav: nav);
      await t.pumpWidget(MaterialApp(navigatorKey: nav, theme: buildTheme(Brightness.dark), home: const Scaffold(body: SizedBox())));

      // máy khác xin đăng nhập bằng QR
      SharedPreferences.setMockInitialValues({'server': server!});
      final other = Api(await SharedPreferences.getInstance());
      final qr = (await t.runAsync(() => other.post('/api/qrlogin')))! as Map;
      unawaited(dl.handle(Uri.parse('neobusiness://ql/${qr['id']}')));
      await _until(t, () => find.text('Đăng nhập trên thiết bị khác?').evaluate().isNotEmpty, 'hỏi QR');
      await t.tap(find.text('Từ chối'));
      await _until(t, () => find.text('Đã từ chối').evaluate().isNotEmpty, 'đã từ chối');
      final st = (await t.runAsync(() => other.get('/api/qrlogin/${qr['id']}?s=${Uri.encodeQueryComponent('${qr['secret']}')}')))! as Map;
      expect(st['status'], 'denied');

      final inv = (await t.runAsync(() => s.api.post('/api/hr/invites', {'label': 'thử link'})))! as Map;
      unawaited(dl.handle(Uri.parse('https://bexbusiness.xyz/join/${(inv['invite'] as Map)['code']}')));
      await _until(t, () => find.textContaining('Tham gia ').evaluate().isNotEmpty, 'hỏi tham gia');
      await t.tap(find.text('Huỷ'));
      await t.pumpAndSettle();

      unawaited(dl.handle(Uri.parse('https://bexbusiness.xyz/reset/$_token')));
      await _until(t, () => find.text('Đường dẫn đã hết hạn').evaluate().isNotEmpty, 'màn đặt lại');
      expect(find.text('Đặt mật khẩu'), findsOneWidget, reason: 'mở đè lên app');
      await t.tap(find.text('← Đăng nhập'));
      await t.pumpAndSettle();
      expect(find.byType(LoginScreen), findsNothing, reason: 'rời màn là đóng');
      await _end(t, s);
    });

    testWidgets('khung chat: kéo thả + dán ảnh gửi lên máy chủ, cỡ chữ, phím tắt', (t) async {
      t.view.physicalSize = const Size(1200, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final s = (await t.runAsync(() async {
        final s = await _login('huy@neo.test');
        final ch = s.channels.firstWhere((c) => !c.isVoice);
        await s.open('c:${ch.id}');
        return s;
      }))!;
      final key = s.conv!;
      // máy kiểm thử không có plugin bộ nhớ tạm: giả lập kênh "pasteboard" và chữ của hệ thống
      Object? clipImage;
      String? clipText;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('pasteboard'), (c) async => switch (c.method) {
        'files' => <String>[],
        'image' => clipImage,
        _ => null,
      });
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async => c.method == 'Clipboard.getData' && clipText != null ? {'text': clipText} : null);
      addTearDown(() {
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('pasteboard'), null);
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });

      await t.pumpWidget(MaterialApp(theme: buildTheme(Brightness.dark), home: Scaffold(body: ChatPane(s))));
      await t.pump();

      // kéo thả: quá 50 MB bị từ chối, tệp thường vào khung soạn
      final dropTarget = t.widget<DropTarget>(find.byType(DropTarget));
      dropTarget.onDragDone!(DropDoneDetails(
        files: [DropItemFile.fromData(Uint8List(1), path: '/khong-co/to.bin', length: 51 * 1048576)],
        localPosition: Offset.zero,
        globalPosition: Offset.zero,
      ));
      await _until(t, () => find.text('"to.bin" lớn hơn 50 MB').evaluate().isNotEmpty, 'báo tệp quá lớn');
      dropTarget.onDragDone!(_drop('keo-tha.txt', utf8.encode('xin chào từ kéo thả')));
      await _until(t, () => find.text('keo-tha.txt').evaluate().isNotEmpty, 'tệp vào khung soạn');

      // Ctrl+V: chỉ có ảnh thì đính kèm ảnh; có chữ thì dán chữ
      clipText = null;
      clipImage = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');
      await t.tap(find.byType(TextField));
      await _keys(t, [LogicalKeyboardKey.controlLeft], LogicalKeyboardKey.keyV);
      await _until(t, () => find.textContaining('anh-dan-').evaluate().isNotEmpty, 'ảnh dán');
      clipText = 'dán chữ';
      await _keys(t, [LogicalKeyboardKey.controlLeft], LogicalKeyboardKey.keyV);
      await _until(t, () => t.widget<TextField>(find.byType(TextField)).controller!.text == 'dán chữ', 'chữ dán');

      // Shift+Enter không gửi; Enter gửi kèm 2 tệp
      final before = s.messages[key]!.length;
      await _keys(t, [LogicalKeyboardKey.shiftLeft], LogicalKeyboardKey.enter);
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      expect(s.messages[key]!.length, before, reason: 'Shift+Enter không gửi');
      final tag = 'Tệp kéo thả ${DateTime.now().millisecondsSinceEpoch}';
      await t.enterText(find.byType(TextField), '$tag https://neoworld.vn/tai-lieu.');
      await _keys(t, [], LogicalKeyboardKey.enter);
      await _until(t, () => s.messages[key]!.length > before, 'gửi tin');
      final sent = s.messages[key]!.last;
      expect(sent.files.map((f) => f['name']), containsAll(['keo-tha.txt', startsWith('anh-dan-')]));
      expect(find.byType(InputChip), findsNothing, reason: 'khung soạn đã trống');

      // link trong tin bấm được (không lấy dấu chấm cuối)
      final rich = t.widget<RichText>(find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText().contains(tag)));
      final spans = <TextSpan>[];
      rich.text.visitChildren((x) {
        if (x is TextSpan && x.recognizer != null) spans.add(x);
        return true;
      });
      expect(spans.map((x) => x.text), ['https://neoworld.vn/tai-lieu']);

      // cỡ chữ: đổi ở Cài đặt là chat đổi ngay
      double fontOf() => t.widget<RichText>(find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText().contains(tag))).text.style!.fontSize!;
      expect(fontOf(), 15);
      msgFontSize.value = 19;
      await t.pump();
      expect(fontOf(), 19);
      msgFontSize.value = 15;
      await t.pump();

      // mũi tên lên: sửa tin cuối của mình ngay trong khung soạn; Esc huỷ; Enter lưu
      await _keys(t, [], LogicalKeyboardKey.arrowUp);
      expect(find.text('Đang sửa tin nhắn · Enter để lưu, Esc để huỷ'), findsOneWidget);
      expect(t.widget<TextField>(find.byType(TextField)).controller!.text, sent.body);
      await _keys(t, [], LogicalKeyboardKey.escape);
      expect(find.text('Đang sửa tin nhắn · Enter để lưu, Esc để huỷ'), findsNothing);
      expect(t.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
      await _keys(t, [], LogicalKeyboardKey.arrowUp);
      await t.enterText(find.byType(TextField), '$tag (đã chỉnh)');
      await _keys(t, [], LogicalKeyboardKey.enter);
      await _until(t, () => s.messages[key]!.last.edited, 'lưu sửa');
      expect(s.messages[key]!.last.body, '$tag (đã chỉnh)');
      expect(s.messages[key]!.length, before + 1, reason: 'sửa, không gửi tin mới');

      await _end(t, s);
    });

    testWidgets('Kho file: kéo thả tệp vào là tải lên kho đang mở', (t) async {
      t.view.physicalSize = const Size(1200, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final s = (await t.runAsync(() => _login('huy@neo.test')))!;
      await t.pumpWidget(MaterialApp(theme: buildTheme(Brightness.dark), home: Scaffold(body: DrivePage(s))));
      await _until(t, () => t.widgetList<DropTarget>(find.byType(DropTarget)).any((d) => d.enable), 'kho ghi được');
      final name = 'tha-vao-kho-${DateTime.now().millisecondsSinceEpoch}.txt';
      t.widget<DropTarget>(find.byType(DropTarget)).onDragDone!(_drop(name, utf8.encode('nội dung kho')));
      await _until(t, () => find.text('Đã tải lên 1 tệp').evaluate().isNotEmpty, 'tải lên kho');
      await _until(t, () => find.text(name).evaluate().isNotEmpty, 'tệp hiện trong kho');
      await _end(t, s);
    });
  }, skip: server == null ? 'cần NEO_SERVER' : false);
}
