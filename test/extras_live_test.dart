// Âm báo, thông báo, gọi 1-1, nhắc lịch, câu báo chung. Chạy với máy chủ thử (bản sao dữ liệu mẫu):
// NEO_SERVER=http://127.0.0.1:4012 flutter test test/extras_live_test.dart
// Tài khoản mẫu (mật khẩu matkhau123): huy (quản trị công ty), tranthithuha (nhân viên), root (chủ nền tảng).
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:neobusiness/api.dart';
import 'package:neobusiness/notify.dart';
import 'package:neobusiness/sfx.dart';
import 'package:neobusiness/store.dart';
import 'package:neobusiness/voice.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'settings_live_test.dart' show enable2fa;

/// Ghi lại thông báo thật sự hiện lên hệ thống (đã qua công tắc `notify`).
class _RecNotifier extends Notifier {
  final shown = <String>[];
  @override
  Future<void> init() async {}
  @override
  Future<void> display(String title, String body, String key) async => shown.add('$title|$body');
}

const pw = 'matkhau123';

Future<Store> signIn(SharedPreferences prefs, String email) async {
  await prefs.remove('session');
  final s = Store(Api(prefs), notifier: _RecNotifier());
  await s.login(email, pw);
  expect(s.phase, Phase.ready, reason: 'đăng nhập $email');
  await until(() => s.live, '$email nối WebSocket');
  return s;
}

Future<void> until(bool Function() ok, String what, [int tenths = 80]) async {
  for (var i = 0; i < tenths && !ok(); i++) {
    await Future.delayed(const Duration(milliseconds: 100));
  }
  expect(ok(), isTrue, reason: what);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized(); // kênh nền tảng (WebRTC) báo lỗi thay vì làm hỏng tiến trình
  final server = Platform.environment['NEO_SERVER'];
  final played = <String>[];
  late SharedPreferences prefs;
  late Store h, t;
  final toastsH = <String>[], toastsT = <String>[];
  final subs = <StreamSubscription>[];
  List<String> shown(Store s) => (s.notifier as _RecNotifier).shown;

  setUpAll(() async {
    if (server == null) return;
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'server': server});
    prefs = await SharedPreferences.getInstance();
    Sfx.onPlay = (k, vol, theme) => played.add(k);
    h = await signIn(prefs, 'huy@neo.test');
    t = await signIn(prefs, 'tranthithuha@neo.test');
    subs
      ..add(h.toasts.listen((x) => toastsH.add(x.$1)))
      ..add(t.toasts.listen((x) => toastsT.add(x.$1)));
  });

  tearDownAll(() async {
    for (final s in subs) {
      await s.cancel();
    }
    if (server != null) {
      h.dispose();
      t.dispose();
    }
  });

  setUp(() {
    played.clear();
    toastsH.clear();
    toastsT.clear();
  });

  final skip = server == null ? 'đặt NEO_SERVER để chạy' : false;

  test('âm thanh hệ thống theo cài đặt: âm lượng 0, bộ âm, phát thử', () async {
    final got = <(String, double, String)>[];
    Sfx.onPlay = (k, v, th) => got.add((k, v, th));
    await prefs.setInt('vol', 0);
    await Sfx.play('msg');
    expect(got, isEmpty, reason: 'âm lượng 0 thì im');
    await Sfx.play('msg', force: true);
    expect(got.single.$1, 'msg', reason: 'nghe thử vẫn kêu');
    await prefs.setInt('vol', 40);
    await prefs.setString('sfxTheme', 'retro');
    await Sfx.play('join', ifPref: 'voice.joinTone');
    expect(got.last, ('join', .4, 'retro'));
    await prefs.setBool('voice.joinTone', false);
    await Sfx.play('join', ifPref: 'voice.joinTone');
    expect(got.length, 2, reason: 'tắt âm báo vào phòng');
    await prefs.remove('voice.joinTone');
    await prefs.remove('sfxTheme');
    await prefs.remove('vol');
    Sfx.onPlay = (k, vol, theme) => played.add(k);
  }, skip: skip);

  test('tin nhắn riêng: âm báo theo "sound", thông báo theo "notify" và cửa sổ không được xem', () async {
    await h.openDmWith(t.myId);
    final key = h.conv!;
    await t.open('c:${t.channels.firstWhere((c) => !c.isVoice).id}'); // T đang xem kênh khác
    t.focused = false;

    Future<void> dm(String body) async {
      final before = t.unread[key] ?? 0;
      await h.send(body);
      await until(() => (t.unread[key] ?? 0) == before + 1, 'T nhận "$body"');
      await Future.delayed(const Duration(milliseconds: 300)); // âm báo, thông báo chạy sau một nhịp
    }

    await prefs.setBool('sound', false);
    await prefs.setBool('notify', false);
    await dm('im lặng ${DateTime.now().millisecondsSinceEpoch}');
    expect(played, isNot(contains('dm')), reason: 'tắt âm báo tin nhắn');
    expect(shown(t), isEmpty, reason: 'tắt thông báo thì Notifier không hiện gì');

    await prefs.setBool('sound', true);
    await prefs.setBool('notify', true);
    final body = 'có tiếng ${DateTime.now().millisecondsSinceEpoch}';
    await dm(body);
    expect(played, contains('dm'));
    expect(shown(t).any((s) => s == '${h.me['name']}|$body'), isTrue, reason: 'bật thông báo, cửa sổ ẩn: có thông báo');

    t.focused = true;
    shown(t).clear();
    await dm('đang xem app ${DateTime.now().millisecondsSinceEpoch}');
    expect(shown(t), isEmpty, reason: 'đang xem app thì không bật thông báo hệ thống (như web)');
    await prefs.remove('notify');
  }, skip: skip);

  group('gọi 1-1', () {
    late Voice hv, tv;
    late int tid;
    final msgH = <String>[], msgT = <String>[];
    setUpAll(() async {
      if (server == null) return;
      hv = Voice(h);
      tv = Voice(t);
      subs
        ..add(hv.messages.listen(msgH.add))
        ..add(tv.messages.listen(msgT.add));
      await h.openDmWith(t.myId);
      tid = Store.parse(h.conv!).$2;
      await t.loadDms();
    });
    setUp(() async {
      msgH.clear();
      msgT.clear();
      await until(() => hv.rosterOf('dm:$tid').isEmpty && tv.rosterOf('dm:$tid').isEmpty, 'phòng gọi trống');
    });

    Future<void> ring() async {
      await hv.startCall(tid);
      expect(hv.chId, 'dm:$tid');
      expect(hv.callOut, tid, reason: 'H đang đổ chuông');
      await until(() => tv.incoming != null, 'T có cuộc gọi đến');
      expect(tv.incoming!['from'], h.myId);
      expect(played, containsAll(['peer', 'remind']), reason: 'chuông gọi đi / gọi đến');
    }

    test('đổ chuông, thông báo khi app ở nền, từ chối', () async {
      await prefs.setBool('notify', true);
      t.focused = false;
      shown(t).clear();
      await ring();
      expect(shown(t), contains('${h.me['name']} đang gọi|Cuộc gọi thoại'));
      await tv.answer('no');
      await until(() => hv.chId == null, 'H rời phòng khi bị từ chối');
      expect(msgH, contains('${t.me['name']} đã từ chối cuộc gọi'));
      expect(hv.callOut, isNull);
      expect(played, contains('leave'));
      t.focused = true;
      await prefs.remove('notify');
    }, skip: skip);

    test('nghe máy: hai bên cùng phòng, hết đổ chuông, âm vào phòng theo cài đặt', () async {
      await prefs.setBool('voice.joinTone', false);
      await ring();
      await tv.answer('audio');
      expect(tv.incoming, isNull);
      await until(() => tv.chId == 'dm:$tid' && tv.confirmed, 'T vào cuộc gọi');
      await until(() => hv.callOut == null, 'H thôi đổ chuông khi T nghe');
      expect(played, isNot(contains('join')), reason: 'tắt âm báo vào phòng');
      expect(played, contains('peer'));
      await tv.leave();
      await hv.leave();
      await prefs.remove('voice.joinTone');
    }, skip: skip);

    test('người gọi huỷ: bên nhận thấy cuộc gọi nhỡ', () async {
      await ring();
      await hv.leave();
      await until(() => tv.incoming == null, 'T hết đổ chuông');
      expect(msgT, contains('Cuộc gọi nhỡ từ ${h.me['name']}'));
    }, skip: skip);

    test('không ai nghe: hết giờ thì tự huỷ', () async {
      Voice.ringFor = const Duration(seconds: 2);
      await ring();
      await until(() => hv.chId == null, 'H tự rời sau khi hết giờ');
      expect(msgH, contains('${t.me['name']} không trả lời'));
      await until(() => tv.incoming == null, 'T hết đổ chuông');
      expect(msgT, contains('Cuộc gọi nhỡ từ ${h.me['name']}'));
      Voice.ringFor = const Duration(seconds: 35);
    }, skip: skip);
  });

  test('nhắc lịch 10 phút trước giờ họp, mỗi sự kiện một lần', () async {
    final now = DateTime.now();
    final soon = 'Họp gấp ${now.millisecondsSinceEpoch}', later = 'Họp chiều ${now.millisecondsSinceEpoch}';
    Future<void> ev(String title, Duration after) => h.api.post('/api/events', {
      'title': title,
      'location': 'Phòng họp A',
      'kind': 'meeting',
      'startAt': now.add(after).millisecondsSinceEpoch,
      'endAt': now.add(after + const Duration(minutes: 30)).millisecondsSinceEpoch,
    });
    await ev(soon, const Duration(minutes: 9));
    await ev(later, const Duration(minutes: 25));
    await until(() => h.upcoming.any((e) => e['title'] == later), 'H tải lại lịch khi có sự kiện mới');
    h.checkReminders();
    await Future.delayed(Duration.zero); // câu báo đi qua luồng phát
    final at = now.add(const Duration(minutes: 9));
    final hhmm = '${'${at.hour}'.padLeft(2, '0')}:${'${at.minute}'.padLeft(2, '0')}';
    expect(toastsH, contains('Sắp tới: $soon lúc $hhmm · Phòng họp A'));
    expect(toastsH.any((x) => x.contains(later)), isFalse, reason: 'còn 25 phút: chưa nhắc');
    expect(played, contains('remind'));
    h.checkReminders();
    await Future.delayed(Duration.zero);
    expect(toastsH.where((x) => x.contains(soon)).length, 1, reason: 'không nhắc lại');
    h.checkReminders(now.add(const Duration(minutes: 16))); // đồng hồ giả: 16 phút sau
    await Future.delayed(Duration.zero);
    expect(toastsH.where((x) => x.contains(later)).length, 1);
  }, skip: skip);

  test('câu báo chung: ứng tuyển (job-apply), kết quả ứng tuyển (job-decided), việc được giao', () async {
    // công ty thứ hai: người của công ty đó ứng tuyển vào NEOWORLD và nhận kết quả qua WebSocket
    await prefs.remove('session');
    final root = Store(Api(prefs), notifier: _RecNotifier());
    await root.login('root@neo.test', pw);
    await enable2fa(root); // Quản lý nền tảng cần xác thực 2 lớp (dữ liệu thử là bản sao, không cần tắt lại)
    await root.api.post('/api/platform/settings', {'signupBusiness': true});
    root.dispose();
    await prefs.remove('session');
    final b = Store(Api(prefs), notifier: _RecNotifier());
    final toastsB = <String>[];
    subs.add(b.toasts.listen((x) => toastsB.add(x.$1)));
    await b.api.post('/api/signup', {'accountType': 'business', 'name': 'Chủ Cty Hai', 'company': 'Cty Hai', 'email': 'b${DateTime.now().microsecondsSinceEpoch}@neo.test', 'password': pw});
    await b.start();
    expect(b.phase, Phase.ready);
    await until(() => b.live, 'Cty Hai nối WebSocket');

    final title = 'CTV gọi thử ${DateTime.now().millisecondsSinceEpoch}';
    final id = (await h.api.post('/api/hr/jobs', {'title': title, 'kind': 'ctv', 'location': 'Từ xa', 'salary': 'Thoả thuận', 'description': 'Thử'}) as Map)['id'];
    await b.api.post('/api/jobs/$id/apply', {'note': 'thử', 'phone': '0900000000'});
    await until(() => toastsH.contains('Chủ Cty Hai ứng tuyển $title'), 'H thấy câu báo ứng tuyển');
    expect(played, contains('remind'));

    final app = (((await h.api.get('/api/hr/jobs') as Map)['jobs'] as List).cast<Map>().firstWhere((j) => j['id'] == id)['applicants'] as List).cast<Map>().single;
    await h.api.post('/api/hr/applications/${app['id']}', {'status': 'accepted'});
    await until(() => toastsB.contains('${h.company['name']} nhận hồ sơ $title'), 'Cty Hai thấy kết quả ứng tuyển');

    // việc được giao: câu báo + âm + thông báo "Việc mới" (cửa sổ ẩn)
    await prefs.setBool('notify', true);
    t.focused = false;
    final task = 'Việc gọi thử ${DateTime.now().millisecondsSinceEpoch}';
    await h.saveTask({'title': task, 'assigneeId': t.myId, 'points': 5, 'dueAt': DateTime.now().add(const Duration(days: 1)).millisecondsSinceEpoch});
    await until(() => toastsT.contains('${h.me['name']} giao việc cho bạn: $task'), 'T thấy câu báo việc mới');
    await until(() => shown(t).contains('Việc mới|${h.me['name']}: $task'), 'T có thông báo việc mới');
    t.focused = true;
    await prefs.remove('notify');
    b.dispose();
  }, skip: skip, timeout: const Timeout(Duration(minutes: 2)));
}
