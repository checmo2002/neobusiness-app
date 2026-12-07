// AI biên bản họp: ghi âm từng đoạn, gửi lên, bỏ đoạn tắt mic, biên bản về kênh chỉ đọc. Chạy với máy chủ thử chế độ giả AI:
// BEX_AI_MOCK=1 BEX_AI_GRACE=3000 PORT=4031 BEX_DATA_DIR=<bản sao dữ liệu mẫu> node server.js
// NEO_SERVER=http://127.0.0.1:4031 NEO_DATA=<thư mục dữ liệu đó> flutter test test/rec_live_test.dart
// Cần một người khác (Phạm Anh Tuấn) đang ở phòng họp 14 trước, vd. bản web qua Playwright, để phòng không trống khi Khôi vào.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:neobusiness/api.dart';
import 'package:neobusiness/sfx.dart';
import 'package:neobusiness/voice.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'extras_live_test.dart' show signIn, until;

/// 100 ms tiếng 440 Hz mỗi lần, PCM 16-bit 16 kHz mono (như micro thật gửi về).
Stream<Uint8List> tone() => Stream.periodic(const Duration(milliseconds: 100), (n) {
  final b = ByteData(3200);
  for (var i = 0; i < 1600; i++) {
    b.setInt16(i * 2, (8000 * math.sin(2 * math.pi * 440 * (n * 1600 + i) / 16000)).round(), Endian.little);
  }
  return b.buffer.asUint8List();
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final server = Platform.environment['NEO_SERVER'];
  final data = Platform.environment['NEO_DATA'];
  final skip = server == null || data == null ? 'cần NEO_SERVER và NEO_DATA (máy chủ thử BEX_AI_MOCK=1)' : null;

  test('wav16k: header WAV PCM 16 kHz mono 16-bit đúng chuẩn', () {
    final w = wav16k(Uint8List(32000));
    final h = ByteData.sublistView(w);
    expect(String.fromCharCodes(w.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(w.sublist(8, 16)), 'WAVEfmt ');
    expect(h.getUint32(4, Endian.little), 36 + 32000);
    expect([h.getUint16(20, Endian.little), h.getUint16(22, Endian.little), h.getUint32(24, Endian.little), h.getUint16(34, Endian.little)], [1, 1, 16000, 16]);
    expect(String.fromCharCodes(w.sublist(36, 40)), 'data');
    expect(h.getUint32(40, Endian.little), 32000);
    expect(w.length, 44 + 32000);
  });

  test('ghi âm AI từ app: nhãn cho người ngoài phòng, gửi đoạn WAV, bỏ đoạn tắt mic, biên bản về kênh chỉ đọc', () async {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({'server': server!});
    final prefs = await SharedPreferences.getInstance();
    final played = <String>[];
    Sfx.onPlay = (k, _, _) => played.add(k);
    Voice.fakeMic = tone;
    Voice.recChunk = const Duration(seconds: 4);
    final k = await signIn(prefs, 'leminhkhoi@neo.test'); // chủ trì phòng họp Kinh doanh (14)
    final h = await signIn(prefs, 'huy@neo.test'); // quản trị, ở ngoài phòng
    final kv = Voice(k), hv = Voice(h);
    final toasts = <String>[];
    final sub = kv.messages.listen(toasts.add);
    expect(k.boot['aiNotes'], isTrue, reason: 'máy chủ thử phải chạy BEX_AI_MOCK=1');

    await until(() => kv.rosterOf(14).any((r) => r['userId'] == 6), 'Tuấn (web) đã ở phòng 14', 900);
    await kv.join(14);
    await until(() => kv.confirmed, 'Khôi vào phòng');
    kv.noMic = false; // bài thử không có WebRTC: micro do fakeMic giả
    expect(kv.canRecStart(14), isTrue, reason: 'chủ trì được bật');
    expect(hv.canRecStart(14), isFalse, reason: 'người ngoài phòng / không chủ trì không bật được');

    kv.toggleRec();
    await until(() => kv.recOf(14) != null && hv.recOf(14) != null, 'cả người ngoài phòng cũng thấy phòng đang ghi (REC)');
    final t0 = DateTime.now();
    final sid = kv.recOf(14)!['sessionId'] as String;
    await until(() => toasts.any((x) => x.contains('Cuộc họp đang được ghi âm để AI viết biên bản (bạn đã bật)')), 'toast bắt đầu');
    expect(played, contains('rec'), reason: '3 tiếng bíp');

    Future<void> at(int s) => Future.delayed(t0.add(Duration(seconds: s)).difference(DateTime.now()));
    File f(int seq) => File('$data/rec/$sid/5-$seq.wav');
    await at(5);
    expect(f(0).existsSync(), isTrue, reason: 'đoạn 0 (0–4 s) đã gửi');
    expect(String.fromCharCodes(f(0).readAsBytesSync().sublist(0, 4)), 'RIFF');
    kv.toggleMute(); // tắt mic giữa đoạn 1 (4–8 s), suốt đoạn 2 (8–12 s)
    await at(13);
    kv.toggleMute(); // bật lại trong đoạn 3 (12–16 s)
    await at(14);
    expect(f(1).existsSync(), isTrue, reason: 'đoạn 1 có lúc bật mic: gửi');
    final pcm1 = ByteData.sublistView(f(1).readAsBytesSync(), 44);
    final n1 = pcm1.lengthInBytes ~/ 2;
    expect(n1, closeTo(64000, 3200), reason: '≈4 giây');
    bool loud(int from, int to) => [for (var i = from; i < to; i++) pcm1.getInt16(i * 2, Endian.little)].any((v) => v.abs() > 1000);
    expect(loud(0, 8000), isTrue, reason: 'đầu đoạn 1 có tiếng');
    expect(loud(n1 - 32000, n1), isFalse, reason: 'lúc tắt mic chỉ có im lặng, không lọt tiếng');
    expect(f(2).existsSync(), isFalse, reason: 'đoạn 2 tắt mic suốt: không gửi');

    kv.toggleRec(); // dừng: gửi nốt đoạn 3 (12–14 s)
    await until(() => kv.recOf(14) == null && hv.recOf(14) == null, 'hết nhãn ghi âm');
    await until(() => toasts.any((x) => x == 'Lê Minh Khôi đã dừng ghi âm. Trợ lý AI đang viết biên bản vào kênh #biên-bản-họp.'), 'toast dừng');
    await until(() => f(3).existsSync(), 'đoạn cuối gửi sau khi dừng', 40);

    await until(() => k.channels.any((c) => c.j['ai'] == true && c.deptId == 4), 'kênh biên-bản-họp hiện ra (refresh)', 200);
    final notes = k.channels.firstWhere((c) => c.j['ai'] == true && c.deptId == 4);
    expect(notes.j['readOnly'], isTrue);
    late Map msg;
    for (var i = 0; i < 60; i++) {
      final list = ((await k.api.get('/api/channels/${notes.id}/messages')) as Map)['messages'] as List;
      final m = list.cast<Map>().where((x) => x['userId'] == 10).lastOrNull;
      if (m != null) {
        msg = m;
        break;
      }
      await Future.delayed(const Duration(milliseconds: 500));
    }
    expect(msg['body'], contains('## Tóm tắt'));
    expect((msg['files'] as List).single['name'], endsWith('.txt'));
    await expectLater(k.api.post('/api/channels/${notes.id}/messages', {'body': 'xin chào'}), throwsA(isA<ApiError>().having((e) => e.status, 'status', 403)));

    await kv.leave();
    await sub.cancel();
    kv.dispose();
    hv.dispose();
    k.dispose();
    h.dispose();
  }, skip: skip, timeout: const Timeout(Duration(minutes: 3)));
}
