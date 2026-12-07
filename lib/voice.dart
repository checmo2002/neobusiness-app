import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:record/record.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart' show ApiError;
import 'sfx.dart';
import 'store.dart';

/// Một phiên ghi âm AI trên máy này: mốc 0 theo đồng hồ máy (now - elapsed của máy chủ), số đoạn, PCM của đoạn đang ghi.
class _Take {
  _Take(this.id, this.t0);
  final String id;
  final int t0;
  int seq = 0, at = 0;
  bool spoke = false; // trong đoạn có lúc bật mic
  final pcm = BytesBuilder();
  AudioRecorder? mic;
  StreamSubscription<Uint8List>? sub;
  Timer? timer;
}

/// PCM 16-bit 16 kHz mono -> tệp WAV hoàn chỉnh (header 44 byte), máy chủ nhận dạng bằng "RIFF…WAVE".
Uint8List wav16k(Uint8List pcm) {
  const rate = 16000;
  final h = ByteData(44);
  void str(int o, String s) => s.codeUnits.asMap().forEach((i, c) => h.setUint8(o + i, c));
  str(0, 'RIFF');
  h.setUint32(4, 36 + pcm.length, Endian.little);
  str(8, 'WAVEfmt ');
  h.setUint32(16, 16, Endian.little);
  h.setUint16(20, 1, Endian.little); // PCM
  h.setUint16(22, 1, Endian.little); // mono
  h.setUint32(24, rate, Endian.little);
  h.setUint32(28, rate * 2, Endian.little);
  h.setUint16(32, 2, Endian.little);
  h.setUint16(34, 16, Endian.little);
  str(36, 'data');
  h.setUint32(40, pcm.length, Endian.little);
  return (BytesBuilder(copy: false)..add(h.buffer.asUint8List())..add(pcm)).takeBytes();
}

/// Mức chất lượng chia sẻ màn hình, giống web: 720p / 1080p / 2K × 15 / 30 / 60 hình/giây.
class ShareQ {
  const ShareQ(this.res, this.fps, this.hint);
  final int res; // 720 | 1080 | 1440
  final int fps; // 15 | 30 | 60
  final String hint; // text: ưu tiên nét · motion: ưu tiên mượt
  static const sizes = {720: (1280, 720, '720p', 1.5), 1080: (1920, 1080, '1080p', 4.0), 1440: (2560, 1440, '2K', 7.0)};
  static const rates = [15, 30, 60];
  int get w => sizes[res]!.$1;
  int get h => sizes[res]!.$2;
  String get label => sizes[res]!.$3;
  double get mbps => double.parse((sizes[res]!.$4 * (fps == 60 ? 1.7 : fps == 15 ? .6 : 1)).toStringAsFixed(1));
  String get name => '$label $fps';
  String get sub => '$label · $fps hình/giây · ${hint == 'motion' ? 'ưu tiên mượt' : 'ưu tiên nét'}';
  bool get heavy => res == 1440 || fps == 60;
}

/// Một kết nối thẳng tới một người trong phòng (mesh, giống web).
class Peer {
  Peer(this.uid, this.pc, this.polite);
  final int uid;
  final RTCPeerConnection pc;
  final bool polite; // perfect negotiation: id nhỏ hơn là bên nhường
  bool makingOffer = false, ignoreOffer = false, needOffer = false;
  RTCPeerConnectionState? state;
  DateTime lastAnswer = DateTime(2000);
  int offers = 0;
  final List<RTCRtpSender> screenSenders = [], camSenders = [];
  final Map<String, MediaStream> vids = {}; // mã luồng -> luồng có hình (camera / màn hình)
  final Map<String, List<MediaStreamTrack>> auds = {}; // mã luồng -> tiếng (micro, hoặc âm thanh màn hình)
}

/// Phòng thoại: WebRTC mesh, máy chủ chỉ chuyển tín hiệu qua WebSocket /ws (cùng giao thức với web).
class Voice extends ChangeNotifier {
  /// Bản đang chạy của app, để màn chat / cài đặt gọi tới mà không phải truyền qua mọi lớp.
  static Voice? current;

  Voice(this.store) {
    current = this;
    _sub = store.events.listen(_onEvent);
    store.addListener(_onStore);
    Sfx.deafened = () => deafened;
    Sfx.inCall = () => chId != null;
    _seedRosters();
    SharedPreferences.getInstance().then((p) {
      _prefs = p;
      muted = p.getBool('voice.muted') ?? false;
      deafened = p.getBool('voice.deafened') ?? false;
      for (final k in ['uvol', 'svol', 'umute', 'smute']) {
        final raw = p.getString('voice.$k');
        if (raw != null) _pref[k] = (jsonDecode(raw) as Map).map((a, b) => MapEntry(int.parse('$a'), b));
      }
      notifyListeners();
    });
  }
  final Store store;
  StreamSubscription? _sub;
  SharedPreferences? _prefs;
  final _msgs = StreamController<String>.broadcast();

  /// Câu báo ngắn cho người dùng (hiện bằng SnackBar, xem VoiceToasts).
  Stream<String> get messages => _msgs.stream;
  void toast(String s) => _msgs.add(s);

  // ---- danh sách người trong mọi phòng mình thấy (voice-state), khoá là '2' hoặc 'dm:5'
  final Map<String, List<Map<String, dynamic>>> rosters = {};
  final Map<String, Map<String, dynamic>> cfgs = {};
  Object? _bootSeen;
  List<Map<String, dynamic>> rosterOf(Object? chId) => rosters['$chId'] ?? const [];
  Map<String, dynamic>? member(int uid, [Object? ch]) => rosterOf(ch ?? chId).where((r) => r['userId'] == uid).firstOrNull;
  Map<String, dynamic> cfgOf(Object? ch) => cfgs['$ch'] ?? const {};
  int get maxPeople => (store.boot['voiceMax'] ?? 12) as int;

  // ---- trạng thái của mình
  Object? chId; // phòng đang ở (số, hoặc 'dm:<id>')
  Object? viewing; // phòng đang mở trên màn hình (có thể chưa vào)
  bool confirmed = false, noMic = false, muted = false, deafened = false, _preDeafMuted = false, _joining = false;
  MediaStream? local, screen, cam;
  ShareQ? shareQ;
  final Map<int, Peer> peers = {};
  final Set<int> speaking = {};
  final Map<int, String> sstat = {}; // số liệu màn hình chia sẻ: uid -> chữ
  final Set<int> sstatWarn = {};
  int? focus; // màn hình đang xem lớn
  List<Map<String, dynamic>> _ice = [];
  final Map<int, Future<void>> _chains = {};
  final Map<String, RTCVideoRenderer> _rend = {};
  final Map<String, double> _volSet = {};
  final Map<int, DateTime> _speakUntil = {};
  final Map<String, (int, DateTime)> _bytes = {};
  Timer? _tick;
  int _n = 0;
  bool _ticking = false, _wasLive = false;
  static const _screenCh = MethodChannel('neobusiness/screen');

  int get myId => store.myId;
  bool get mobile => Platform.isAndroid || Platform.isIOS;
  bool get canShareScreen => !Platform.isIOS;

  /// Mở màn hình một phòng (chưa vào): giống bấm tên phòng trên web.
  void open(Object id) {
    viewing = id;
    notifyListeners();
  }

  void setFocus(int uid) {
    focus = uid;
    notifyListeners();
  }

  Channel? channel(Object? id) => id is int ? store.channels.where((c) => c.id == id).firstOrNull : null;
  bool isMeeting(Object? id) => channel(id)?.j['mode'] == 'meeting';
  bool get amHost => chId != null && isMeeting(chId) && channel(chId)?.j['canHost'] == true;
  bool get amSpeaker {
    if (chId == null || !isMeeting(chId)) return true;
    final r = member(myId);
    return r != null ? r['speaker'] != false : amHost;
  }

  bool speakerOf(int uid) => !isMeeting(chId) || member(uid)?['speaker'] != false;

  /// Tên hiển thị của phòng (kênh, hoặc "Gọi riêng với …").
  String nameOf(Object? id) {
    if (id is String && id.startsWith('dm:')) {
      final t = store.dms.where((d) => 'dm:${d.id}' == id).firstOrNull;
      return t == null ? 'Cuộc gọi' : '${t.other['name']}';
    }
    return channel(id)?.name ?? '';
  }

  String scopeOf(Object? id) {
    if (id is String) return 'Gọi riêng';
    final c = channel(id);
    if (c == null) return '';
    if (c.teamId != null) return 'Nhóm riêng tư';
    if (c.deptId == null) return 'Toàn công ty';
    return store.departments.where((d) => d['id'] == c.deptId).firstOrNull?['name'] as String? ?? 'Phòng ban';
  }

  /// Đang kết nối: chưa được máy chủ xác nhận, hoặc còn người đang dò đường.
  bool get pending => chId != null && (!confirmed || peers.values.any((p) => p.state == null || p.state == RTCPeerConnectionState.RTCPeerConnectionStateNew || p.state == RTCPeerConnectionState.RTCPeerConnectionStateConnecting));
  int get failed => peers.values.where((p) => p.state == RTCPeerConnectionState.RTCPeerConnectionStateFailed || p.state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected).length;

  /// 'connected' | 'pending' | 'lost' cho khung của một người.
  String linkOf(int uid) {
    if (uid == myId) return 'connected';
    final s = peers[uid]?.state;
    if (s == RTCPeerConnectionState.RTCPeerConnectionStateConnected) return 'connected';
    if (s == RTCPeerConnectionState.RTCPeerConnectionStateFailed || s == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) return 'lost';
    return 'pending';
  }

  // ---- âm lượng / tắt tiếng riêng từng người, lưu trên máy này (giống web: uvol, umute, svol, smute)
  final Map<String, Map<int, dynamic>> _pref = {};
  int vol(String k, int uid) => ((_pref[k] ?? {})[uid] ?? 100) as int;
  bool flag(String k, int uid) => (_pref[k] ?? {})[uid] == true;
  void setPref(String k, int uid, Object v) {
    final m = _pref[k] ??= {};
    if (v == 100 || v == false) {
      m.remove(uid);
    } else {
      m[uid] = v;
    }
    _prefs?.setString('voice.$k', jsonEncode(m.map((a, b) => MapEntry('$a', b))));
    for (final p in peers.values) {
      _applyVol(p);
    }
    notifyListeners();
  }

  void setVol(String k, int uid, int v) {
    final f = k == 'uvol' ? 'umute' : 'smute';
    if (flag(f, uid) && v > 0) setPref(f, uid, false);
    setPref(k, uid, v);
  }

  bool _isScreenStream(Peer p, String sid) => p.vids.containsKey(sid) || member(p.uid)?['screenId'] == sid;
  bool hasScreenAudio(int uid) {
    if (uid == myId) return screen?.getAudioTracks().isNotEmpty ?? false;
    final p = peers[uid];
    return p != null && p.auds.entries.any((e) => _isScreenStream(p, e.key) && e.value.isNotEmpty);
  }

  void _applyVol(Peer p) {
    for (final e in p.auds.entries) {
      final scr = _isScreenStream(p, e.key);
      final off = deafened || (scr ? flag('smute', p.uid) : (!speakerOf(p.uid) || flag('umute', p.uid)));
      final v = off ? 0.0 : vol(scr ? 'svol' : 'uvol', p.uid) / 100;
      for (final t in e.value) {
        t.enabled = !off; // tắt hẳn đường phát khi tắt loa / tắt tiếng
        if (!off && _volSet[t.id!] != v) {
          _volSet[t.id!] = v;
          Helper.setVolume(v, t).catchError((_) {}); // 0–2 (tới 200% như web)
        }
      }
    }
  }

  bool get _off => muted || deafened || !amSpeaker;

  void _applyMute() {
    final off = _off;
    for (final t in local?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      t.enabled = !off;
    }
    for (final p in peers.values) {
      _applyVol(p);
    }
  }

  void _savePrefs() {
    _prefs?.setBool('voice.muted', muted);
    _prefs?.setBool('voice.deafened', deafened);
  }

  void sendState() {
    if (chId == null) return;
    store.wsSend({
      'type': 'voice-update',
      'muted': muted || deafened || noMic || !amSpeaker,
      'deafened': deafened,
      'screen': screen != null,
      'screenId': screen?.id,
      'video': cam != null,
      'camId': cam?.id,
      'ai': false,
    });
  }

  void toggleMute() {
    if (noMic && chId != null) return toast('Không có micro: bạn đang ở chế độ chỉ nghe');
    if (!amSpeaker) return toast('Bạn đang ở chế độ nghe. Bấm "Giơ tay" để xin phát biểu.');
    if (deafened) {
      deafened = false;
      muted = false;
    } else {
      muted = !muted;
    }
    _changed();
    Sfx.play(muted ? 'mute' : 'unmute');
  }

  void toggleDeafen() {
    if (!deafened) {
      _preDeafMuted = muted;
      deafened = true;
    } else {
      deafened = false;
      muted = _preDeafMuted;
    }
    _changed();
    Sfx.play(deafened ? 'deafen' : 'undeafen');
  }

  void _changed() {
    _savePrefs();
    _applyMute();
    sendState();
    notifyListeners();
  }

  // ---- vào / rời phòng
  String _micError(Object e) {
    final s = '$e';
    if (RegExp('NotAllowed|Permission|denied', caseSensitive: false).hasMatch(s)) {
      return mobile ? 'App chưa được dùng micro. Vào Cài đặt của máy → NeoBusiness, bật Micro rồi thử lại.' : 'Máy chưa cho app dùng micro. Mở quyền Micro cho NeoBusiness trong cài đặt hệ thống rồi thử lại.';
    }
    if (RegExp('NotReadable|busy|in use', caseSensitive: false).hasMatch(s)) return 'Micro đang bị ứng dụng khác chiếm (Zoom, Teams…). Tắt ứng dụng đó rồi thử lại.';
    return 'Không mở được micro: $s';
  }

  bool _on(String k) => _prefs?.getBool(k) ?? true;

  /// "Lật ảnh của tôi như soi gương" (Cài đặt > Giọng nói và video).
  bool get mirrorSelf => _on('voice.mirror');

  Map<String, dynamic> _micConstraints() => {
    'audio': {
      'echoCancellation': _on('voice.ec'),
      'noiseSuppression': _on('voice.ai') || _on('voice.ns'), // app chưa có lọc ồn AI: bật AI thì dùng khử ồn của máy, như Cài đặt
      'autoGainControl': _on('voice.agc'),
      if (_prefs?.getString('voice.mic') != null) 'deviceId': _prefs!.getString('voice.mic'),
    },
    'video': false,
  };

  Future<void> join(Object id, {bool withCam = false}) async {
    viewing = id;
    if (chId == id) {
      notifyListeners();
      if (withCam && cam == null) await toggleCam();
      return;
    }
    if (_joining) return;
    if (!store.live) return toast('Đang mất kết nối máy chủ, thử lại sau giây lát');
    _joining = true;
    try {
      if (chId != null) await leave();
      try {
        final d = await store.api.get('/api/voice/ice');
        if (d is Map && d['ice'] is List) _ice = (d['ice'] as List).cast<Map>().map((x) => x.cast<String, dynamic>()).toList();
      } catch (_) {
        _ice = ((store.boot['ice'] ?? []) as List).cast<Map>().map((x) => x.cast<String, dynamic>()).toList();
      }
      MediaStream? s;
      var none = false;
      try {
        s = await navigator.mediaDevices.getUserMedia(_micConstraints());
      } catch (e) {
        final devs = await navigator.mediaDevices.enumerateDevices().catchError((_) => <MediaDeviceInfo>[]);
        if (devs.any((d) => d.kind == 'audioinput') || RegExp('NotAllowed|Permission|denied', caseSensitive: false).hasMatch('$e')) return toast(_micError(e));
        none = true;
        toast('Không tìm thấy micro: vào phòng ở chế độ chỉ nghe');
      }
      local = s;
      noMic = none || s == null || s.getAudioTracks().isEmpty;
      chId = id;
      confirmed = false;
      _applyMute();
      store.wsSend({'type': 'voice-join', 'channelId': id, 'muted': muted || deafened || noMic, 'deafened': deafened});
      if (mobile) Helper.setSpeakerphoneOn(true).catchError((_) {});
      _tick ??= Timer.periodic(const Duration(milliseconds: 200), (_) => _statsTick());
      notifyListeners();
      if (withCam) await toggleCam();
    } finally {
      _joining = false;
    }
  }

  Future<void> leave({bool notify = true, String? reason}) async {
    if (chId == null) return;
    if (callOut != null) {
      store.wsSend({'type': 'call-cancel', 'threadId': callOut});
      _endOut();
    }
    if (notify) store.wsSend({'type': 'voice-leave'});
    recFlush = _recStop(); // vẫn gửi đoạn cuối: máy chủ còn nhận ~20 giây sau khi dừng
    for (final uid in peers.keys.toList()) {
      await _closePeer(uid);
    }
    for (final s in [local, screen, cam]) {
      for (final t in s?.getTracks() ?? <MediaStreamTrack>[]) {
        await t.stop();
      }
      await s?.dispose();
    }
    if (screen != null && Platform.isAndroid) _screenCh.invokeMethod('stop').catchError((_) => null);
    for (final r in _rend.values) {
      r.srcObject = null;
      await r.dispose();
    }
    _rend.clear();
    _tick?.cancel();
    _tick = null;
    local = screen = cam = null;
    shareQ = null;
    chId = null;
    confirmed = false;
    noMic = false;
    speaking.clear();
    sstat.clear();
    _chains.clear();
    _volSet.clear();
    Sfx.play('leave');
    if (reason != null) toast(reason);
    notifyListeners();
  }

  // ---- máy chủ: sự kiện phòng thoại
  void _seedRosters() {
    final b = store.boot;
    if (identical(b, _bootSeen)) return;
    _bootSeen = b;
    rosters.clear(); // tải lại / đổi công ty: danh sách mới từ máy chủ là đúng nhất
    if (chId is int && channel(chId) == null) leave(notify: false);
    final v = b['voice'];
    if (v is Map) {
      v.forEach((k, list) => rosters['$k'] = (list as List).cast<Map>().map((x) => x.cast<String, dynamic>()).toList());
    }
    recs.clear();
    final r = b['voiceRec'];
    if (r is Map) {
      r.forEach((k, x) {
        if (x is Map) recs['$k'] = x.cast<String, dynamic>();
      });
    }
  }

  void _onStore() {
    _seedRosters();
    if (store.phase != Phase.ready && incoming != null) _closeIncoming();
    if (store.phase != Phase.ready && chId != null) {
      leave(notify: false);
      return;
    }
    // Mất kết nối máy chủ rồi nối lại: vào lại phòng cũ (máy chủ đã cho mình rời phòng khi WebSocket đứt).
    if (store.live && !_wasLive && chId != null) _rejoin();
    _wasLive = store.live;
  }

  Future<void> _rejoin() async {
    for (final uid in peers.keys.toList()) {
      await _closePeer(uid);
    }
    confirmed = false;
    store.wsSend({'type': 'voice-join', 'channelId': chId, 'muted': muted || deafened || noMic, 'deafened': deafened});
    notifyListeners();
  }

  String _name(dynamic uid) => uid is int ? store.userById(uid).name : 'Người chủ trì';

  // ---- AI biên bản họp (REC của web): phòng đang ghi âm thì máy này ghi RIÊNG micro của mình, từng đoạn ~45 giây,
  // mỗi đoạn là một tệp WAV 16 kHz mono hoàn chỉnh, gửi lên máy chủ. Máy chủ chép lời và Neox đăng biên bản.
  final Map<String, Map<String, dynamic>> recs = {}; // phòng đang ghi (voiceRec): '14' -> {sessionId, elapsed, startedBy, byName}
  Map<String, dynamic>? recOf(Object? id) => recs['$id'];
  bool get aiNotes => store.boot['aiNotes'] == true;
  bool canRecStart(Object? id) => id is int && aiNotes && (isMeeting(id) ? amHost : true);
  bool canRecStop(Object? id) => id is int && (isMeeting(id) ? amHost || store.me['isAdmin'] == true : true);
  @visibleForTesting
  static Duration recChunk = const Duration(seconds: 45);
  /// Kiểm thử: thay micro thật bằng luồng PCM 16 kHz mono tự tạo.
  @visibleForTesting
  static Stream<Uint8List> Function()? fakeMic;
  _Take? _take;
  /// Lần gửi đoạn cuối sau khi rời phòng (app chờ nó lúc đóng cửa sổ).
  Future<void>? recFlush;

  void toggleRec() {
    if (recOf(chId) != null) {
      if (!canRecStop(chId)) return toast('Chỉ người chủ trì hoặc quản trị viên được dừng ghi âm');
      return store.wsSend({'type': 'voice-rec', 'action': 'stop'});
    }
    if (!canRecStart(chId)) return toast(aiNotes ? 'Chỉ người chủ trì được bật ghi âm phòng họp' : 'Quản lý nền tảng chưa cài AI biên bản họp');
    store.wsSend({'type': 'voice-rec', 'action': 'start'});
  }

  /// voice-state của phòng mình là nguồn sự thật: có phiên mới thì bắt đầu ghi, hết phiên thì dừng và gửi nốt.
  void _recSync() {
    final r = confirmed ? recOf(chId) : null;
    if (r != null && r['sessionId'] != _take?.id) {
      _recStop();
      final k = _take = _Take('${r['sessionId']}', DateTime.now().millisecondsSinceEpoch - ((r['elapsed'] ?? 0) as num).toInt());
      Sfx.play('rec', force: true);
      toast('Cuộc họp đang được ghi âm để AI viết biên bản (${r['startedBy'] == myId ? 'bạn' : r['byName']} đã bật)');
      _recStart(k);
    } else if (r == null && _take != null) {
      _recStop();
    }
  }

  Future<void> _recStart(_Take k) async {
    if (noMic) return; // chỉ nghe: không có gì để ghi
    final AudioRecorder? mic = fakeMic == null ? AudioRecorder() : null;
    try {
      Stream<Uint8List> pcm;
      if (mic == null) {
        pcm = fakeMic!();
      } else {
        // micro đã chọn ở Cài đặt: WebRTC và bộ ghi đặt mã thiết bị khác nhau, nên khớp theo tên
        final label = (await devices()).where((d) => d.kind == 'audioinput' && d.deviceId == pref('mic')).firstOrNull?.label;
        final dev = label == null ? null : (await mic.listInputDevices()).where((d) => d.label == label).firstOrNull;
        await mic.ios?.manageAudioSession(false); // phiên âm thanh của cuộc gọi do WebRTC giữ
        pcm = await mic.startStream(RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
          device: dev,
          echoCancel: true,
          noiseSuppress: true,
          autoGain: true,
          audioInterruption: AudioInterruptionMode.none,
          androidConfig: const AndroidRecordConfig(audioSource: AndroidAudioSource.voiceCommunication, manageBluetooth: false),
        ));
      }
      if (_take != k) {
        mic?.dispose(); // đã dừng trong lúc mở micro
        return;
      }
      k.mic = mic;
      k.at = DateTime.now().millisecondsSinceEpoch;
      k.spoke = !_off;
      // tắt mic / tắt loa / chế độ nghe: thay bằng im lặng, như luồng WebRTC bị tắt trên web (không lọt tiếng lúc tắt mic)
      k.sub = pcm.listen((b) {
        if (_off) {
          k.pcm.add(Uint8List(b.length));
        } else {
          k.spoke = true;
          k.pcm.add(b);
        }
      }, onError: (_) {});
      k.timer = Timer.periodic(recChunk, (_) => _cut(k));
    } catch (e) {
      mic?.dispose();
      if (_take == k) toast('Không ghi được micro của bạn cho biên bản AI: $e');
    }
  }

  /// Cắt đoạn hiện tại thành một tệp WAV và gửi lên (bỏ đoạn mà mình tắt mic suốt: đỡ tiền chép lời, tránh AI "nghe nhầm" im lặng).
  Future<void>? _cut(_Take k) {
    final pcm = k.pcm.takeBytes(), at = k.at, spoke = k.spoke, seq = k.seq++;
    k.at = DateTime.now().millisecondsSinceEpoch;
    k.spoke = !_off;
    return spoke && pcm.length >= 3200 ? _upload(k.id, seq, at - k.t0, pcm) : null; // < 0,1 giây thì thôi
  }

  Future<void> _recStop() async {
    final k = _take;
    _take = null;
    if (k == null) return;
    k.timer?.cancel();
    await k.mic?.stop().catchError((_) => null);
    await k.sub?.cancel();
    final last = k.sub != null ? _cut(k) : null;
    k.mic?.dispose();
    await last;
  }

  Future<void> _upload(String id, int seq, int t, Uint8List pcm) async {
    final path = '/api/voice/rec/${Uri.encodeComponent(id)}/chunk?seq=$seq&t=${math.max(0, t)}&d=${pcm.length ~/ 32}';
    final body = wav16k(pcm);
    for (var i = 0; i < 3; i++) {
      try {
        await store.api.upload(path, body);
        return;
      } on ApiError catch (e) {
        if (e.status >= 400 && e.status < 500) return; // 4xx (phiên đã xong, không có quyền, quá lớn…): bỏ đoạn, không thử lại
      } catch (_) {} // mất mạng (SocketException…): thử lại bên dưới
      if (i < 2) await Future.delayed(const Duration(seconds: 3)); // 5xx, mất mạng: thử lại tối đa 2 lần
    }
  }

  // ---- gọi 1-1 trong tin nhắn riêng: dùng chung phòng thoại, phòng riêng 'dm:<id>' (giống web CALL)
  int? callOut; // đang đổ chuông gọi đi: mã cuộc trò chuyện
  Map<String, dynamic>? incoming; // cuộc gọi đến đang đổ chuông: {threadId, from, video}
  Timer? _ring, _outT, _incT;
  @visibleForTesting
  static Duration ringFor = const Duration(seconds: 35); // đổ chuông tối đa, như web

  void _ringLoop(String kind) {
    _ring?.cancel();
    Sfx.play(kind, force: true);
    _ring = Timer.periodic(const Duration(milliseconds: 2600), (_) => Sfx.play(kind, force: true));
  }

  void _endOut() {
    callOut = null;
    _outT?.cancel();
    _ring?.cancel();
  }

  /// Tên người bên kia của cuộc gọi.
  String callerName(Map m) => store.dmOf('d:${m['threadId']}')?.other['name'] as String? ?? store.userById(m['from'] as int).name;

  /// Gọi (hoặc vào lại) cuộc gọi trong tin nhắn riêng. [joinOnly]: nghe máy / tham gia, không đổ chuông.
  Future<void> startCall(int threadId, {bool video = false, bool joinOnly = false}) async {
    if (store.dmOf('d:$threadId') == null) await store.loadDms();
    final t = store.dmOf('d:$threadId');
    if (t == null) return;
    if (!t.canSend) return toast('Hai người không còn cùng công ty');
    final room = 'dm:$threadId';
    await join(room, withCam: video);
    if (chId != room || joinOnly || rosterOf(room).any((r) => r['userId'] != myId)) return;
    callOut = threadId;
    store.wsSend({'type': 'call-ring', 'threadId': threadId, 'video': video});
    _ringLoop('peer');
    _outT = Timer(ringFor, () {
      if (callOut == threadId) leave(reason: '${t.other['name']} không trả lời'); // leave() gửi call-cancel
    });
    notifyListeners();
  }

  void _incoming(Map<String, dynamic> m) {
    if (incoming != null) return; // đang có cuộc gọi đến khác: bỏ qua như web
    if (store.dmOf('d:${m['threadId']}') == null) store.loadDms();
    incoming = m;
    _ringLoop('remind');
    final name = callerName(m);
    store.notify('$name đang gọi', m['video'] == true ? 'Cuộc gọi video' : 'Cuộc gọi thoại', 'd:${m['threadId']}');
    _incT = Timer(ringFor, () {
      if (!identical(incoming, m)) return;
      _closeIncoming();
      toast('Cuộc gọi nhỡ từ $name');
    });
    notifyListeners();
  }

  void _closeIncoming() {
    _ring?.cancel();
    _incT?.cancel();
    incoming = null;
    notifyListeners();
  }

  /// Trả lời cuộc gọi đến: 'no' (từ chối) | 'audio' | 'video'.
  Future<void> answer(String how) async {
    final m = incoming;
    if (m == null) return;
    _closeIncoming();
    final id = m['threadId'] as int;
    if (how == 'no') return store.wsSend({'type': 'call-decline', 'threadId': id});
    await startCall(id, video: how == 'video', joinOnly: true);
  }

  void _onEvent(Map<String, dynamic> m) {
    final type = m['type'];
    switch (type) {
      case 'call-incoming':
        return _incoming(m);
      case 'call-cancelled' when incoming != null && incoming!['threadId'] == m['threadId']:
        _closeIncoming();
        return toast('Cuộc gọi nhỡ từ ${store.userById(m['from'] as int).name}');
      case 'call-declined' when callOut != null && callOut == m['threadId']:
        _endOut();
        leave(reason: '${callerName(m)} đã từ chối cuộc gọi');
        return;
    }
    if (type is! String || !type.startsWith('voice-')) return;
    switch (type) {
      case 'voice-state':
        final id = '${m['channelId']}';
        final prev = rosterOf(id).map((r) => r['userId']).toSet();
        rosters[id] = ((m['members'] ?? []) as List).cast<Map>().map((x) => x.cast<String, dynamic>()).toList();
        if (callOut != null && id == 'dm:$callOut' && rosters[id]!.any((r) => r['userId'] != myId)) _endOut(); // bên kia đã nghe
        cfgs[id] = ((m['cfg'] ?? {}) as Map).cast<String, dynamic>();
        if (m['rec'] is Map) {
          recs[id] = (m['rec'] as Map).cast<String, dynamic>();
        } else {
          recs.remove(id);
        }
        if (id == '$chId') {
          final ids = rosters[id]!.map((r) => r['userId']).toList();
          if (confirmed && !ids.contains(myId)) {
            leave(notify: false, reason: 'Đã rời phòng thoại do mất kết nối');
            return;
          }
          if (confirmed) {
            if (ids.any((i) => i != myId && !prev.contains(i))) {
              Sfx.play('peer');
            } else if (prev.any((i) => i != myId && !ids.contains(i))) {
              Sfx.play('peerLeft');
            }
          }
          _applyMute();
          if (!amSpeaker && screen != null) stopScreen();
          _recSync();
        }
        notifyListeners();
      case 'voice-rec' when m['action'] == 'stopped' && '${m['channelId']}' == '$chId':
        Sfx.play('peerLeft');
        toast('${m['reason'] is String && (m['reason'] as String).isNotEmpty ? '${m['reason']}. ' : m['by'] is int ? '${_name(m['by'])} đã dừng ghi âm. ' : ''}Trợ lý AI đang viết biên bản vào kênh #biên-bản-họp.');
      case 'voice-mod':
        final by = _name(m['by']);
        switch (m['action']) {
          case 'allow':
            muted = false;
            _savePrefs();
            Sfx.play('success');
            toast('$by đã cho phép bạn phát biểu. Mic đã bật.');
          case 'revoke':
            muted = true;
            if (screen != null) stopScreen();
            Sfx.play('peerLeft');
            toast('$by đã mời bạn về chế độ nghe');
          case 'mute':
            muted = true;
            Sfx.play('mute', force: true);
            toast('$by đã tắt mic của bạn');
          case 'deny':
            toast('$by chưa cho phát biểu lúc này');
          case 'noscreen':
            if (screen != null) stopScreen();
            toast('$by đã đặt chỉ người chủ trì được chia sẻ màn hình');
        }
        _applyMute();
        sendState();
        notifyListeners();
      case 'voice-hand-up':
        Sfx.play('peer');
        toast('${_name(m['userId'])} đang giơ tay xin phát biểu');
      case 'voice-error-soft':
        toast('${m['error']}');
      case 'voice-joined':
        if ('${m['channelId']}' != '$chId') return;
        confirmed = true;
        Sfx.play('join', ifPref: 'voice.joinTone');
        for (final uid in ((m['peers'] ?? []) as List).cast<int>()) {
          if (!peers.containsKey(uid)) _serial(uid, () async => _makePeer(uid));
        }
        notifyListeners();
      case 'voice-signal':
        final from = m['from'];
        final data = m['data'];
        if (from is int && data is Map) _serial(from, () => _onSignal(from, data.cast<String, dynamic>()));
      case 'voice-peer-left':
        final uid = m['userId'];
        if (uid is int) _serial(uid, () => _closePeer(uid)).then((_) => notifyListeners());
      case 'voice-ended':
        leave(notify: false, reason: m['reason'] as String?);
      case 'voice-error':
        leave(notify: false);
        toast('${m['error']}');
    }
  }

  // Tín hiệu của từng người chạy lần lượt (tạo kết nối, offer, answer, ICE) để không giẫm lên nhau.
  Future<void> _serial(int uid, Future<void> Function() f) {
    final next = (_chains[uid] ?? Future.value()).then((_) => f()).catchError((Object e) => debugPrint('voice $uid: $e'));
    _chains[uid] = next;
    return next;
  }

  void _sig(int to, Map<String, dynamic> data) => store.wsSend({'type': 'voice-signal', 'to': to, 'data': data});

  Future<Peer> _makePeer(int uid) async {
    final pc = await createPeerConnection({'iceServers': _ice, 'sdpSemantics': 'unified-plan'});
    final p = Peer(uid, pc, myId < uid);
    peers[uid] = p;
    pc.onIceCandidate = (c) {
      if ((c.candidate ?? '').isNotEmpty) _sig(uid, {'candidate': c.toMap()});
    };
    pc.onRenegotiationNeeded = () => _renegotiate(p);
    pc.onTrack = (e) {
      if (e.streams.isEmpty) return;
      final s = e.streams.first;
      if (e.track.kind == 'audio') {
        final l = p.auds[s.id] ??= [];
        if (!l.any((t) => t.id == e.track.id)) l.add(e.track);
        _applyVol(p);
      } else {
        p.vids[s.id] = s;
        _applyVol(p); // luồng có hình: tiếng đi kèm là âm thanh màn hình
      }
      notifyListeners();
    };
    pc.onRemoveTrack = (s, t) {
      if (t.kind == 'video') p.vids.remove(s.id);
      p.auds[s.id]?.removeWhere((x) => x.id == t.id);
      notifyListeners();
    };
    pc.onConnectionState = (st) {
      p.state = st;
      if (st == RTCPeerConnectionState.RTCPeerConnectionStateFailed) pc.restartIce();
      notifyListeners();
    };
    pc.onSignalingState = (st) {
      if (st != RTCSignalingState.RTCSignalingStateStable) return;
      if (p.needOffer) _serial(uid, () => _offer(p)); // thay đổi đến lúc đang thương lượng: gửi offer bù
      if (screen != null) {
        for (final snd in p.screenSenders) {
          _tune(snd, shareQ!);
        }
      }
    };
    final mic = local?.getAudioTracks().firstOrNull;
    if (mic != null) {
      await pc.addTrack(mic, local!);
    } else {
      await pc.addTransceiver(kind: RTCRtpMediaType.RTCRtpMediaTypeAudio, init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly));
    }
    if (screen != null) {
      for (final t in screen!.getTracks()) {
        p.screenSenders.add(await pc.addTrack(t, screen!));
      }
    }
    final ct = cam?.getVideoTracks().firstOrNull;
    if (ct != null) p.camSenders.add(await pc.addTrack(ct, cam!));
    notifyListeners();
    return p;
  }

  // Gọi cả khi tự thêm / bớt luồng, không chỉ chờ sự kiện của thư viện (sự kiện đó có lúc đến sai thời điểm).
  void _renegotiate(Peer p) {
    p.needOffer = true;
    _serial(p.uid, () => _offer(p));
  }

  Future<void> _offer(Peer p) async {
    if (peers[p.uid] != p) return;
    final st = await p.pc.getSignalingState();
    if (!p.needOffer || st != RTCSignalingState.RTCSignalingStateStable) return; // chưa ổn định: onSignalingState gọi lại
    // Web xét "đụng offer" trước khi kịp nhận xong answer: offer gửi ngay sau answer dễ bị web bỏ qua, nên chờ một chút.
    if (DateTime.now().difference(p.lastAnswer) < const Duration(milliseconds: 800)) {
      Timer(const Duration(milliseconds: 800), () => _serial(p.uid, () => _offer(p)));
      return;
    }
    await _sendOffer(p);
  }

  Future<void> _sendOffer(Peer p) async {
    try {
      p.makingOffer = true;
      p.needOffer = false;
      final o = await p.pc.createOffer();
      await p.pc.setLocalDescription(o);
      _sig(p.uid, {'description': {'type': o.type, 'sdp': o.sdp}});
    } finally {
      p.makingOffer = false;
    }
    // Bên kia (không nhường) có thể đã bỏ qua offer này: 4 giây chưa có answer thì gửi lại offer mới.
    final n = ++p.offers;
    Timer(const Duration(seconds: 4), () => _serial(p.uid, () async {
      if (peers[p.uid] != p || p.offers != n || await p.pc.getSignalingState() != RTCSignalingState.RTCSignalingStateHaveLocalOffer) return;
      await _sendOffer(p);
    }));
  }

  Future<void> _onSignal(int from, Map<String, dynamic> data) async {
    if (chId == null) return;
    var p = peers[from];
    final d = data['description'];
    if (d is Map) {
      final type = d['type'] as String?;
      if (p == null) {
        if (type != 'offer') return;
        p = await _makePeer(from);
      }
      final st = await p.pc.getSignalingState();
      final collision = type == 'offer' && (p.makingOffer || st != RTCSignalingState.RTCSignalingStateStable);
      p.ignoreOffer = !p.polite && collision;
      if (p.ignoreOffer) return;
      if (collision) {
        p.needOffer = true; // offer của mình bị bỏ: thương lượng lại sau
        try {
          await p.pc.setLocalDescription(RTCSessionDescription('', 'rollback'));
        } catch (_) {} // libwebrtc mới tự rollback khi nhận offer
      }
      await p.pc.setRemoteDescription(RTCSessionDescription(d['sdp'] as String?, type));
      if (type == 'offer') {
        final a = await p.pc.createAnswer();
        await p.pc.setLocalDescription(a);
        _sig(from, {'description': {'type': a.type, 'sdp': a.sdp}});
        p.lastAnswer = DateTime.now();
      }
    } else if (data['candidate'] is Map && p != null) {
      final c = data['candidate'] as Map;
      if ((c['candidate'] ?? '') == '') return;
      try {
        await p.pc.addCandidate(RTCIceCandidate(c['candidate'] as String?, c['sdpMid'] as String?, c['sdpMLineIndex'] as int?));
      } catch (e) {
        if (!p.ignoreOffer) debugPrint('voice ice: $e');
      }
    }
  }

  Future<void> _closePeer(int uid) async {
    final p = peers.remove(uid);
    if (p == null) return;
    for (final k in ['cam$uid', 'scr$uid']) {
      final r = _rend.remove(k);
      if (r != null) {
        r.srcObject = null;
        await r.dispose();
      }
    }
    speaking.remove(uid);
    sstat.remove(uid);
    try {
      await p.pc.close();
    } catch (_) {}
  }

  // ---- camera
  Future<void> toggleCam() async {
    if (chId == null) return;
    if (cam != null) return stopCam();
    final MediaStream s;
    try {
      s = await navigator.mediaDevices.getUserMedia({
        'audio': false,
        'video': {
          'width': 640,
          'height': 360,
          'frameRate': 24,
          if (mobile) 'facingMode': 'user',
          if (_prefs?.getString('voice.cam') != null) 'deviceId': _prefs!.getString('voice.cam'),
        },
      });
    } catch (e) {
      final t = '$e';
      return toast(RegExp('NotAllowed|Permission|denied', caseSensitive: false).hasMatch(t)
          ? 'App chưa được dùng camera. Mở quyền Camera cho NeoBusiness trong cài đặt của máy rồi thử lại.'
          : RegExp('NotFound|no device', caseSensitive: false).hasMatch(t)
          ? 'Không tìm thấy camera trên máy này'
          : 'Không mở được camera: $t');
    }
    if (chId == null) {
      for (final t in s.getTracks()) {
        await t.stop();
      }
      return;
    }
    cam = s;
    final track = s.getVideoTracks().first;
    track.onEnded = stopCam;
    for (final p in peers.values) {
      p.camSenders.add(await p.pc.addTrack(track, s));
      _renegotiate(p);
    }
    sendState();
    notifyListeners();
    Sfx.play('unmute');
  }

  Future<void> stopCam() async {
    final s = cam;
    if (s == null) return;
    cam = null;
    for (final p in peers.values) {
      for (final snd in p.camSenders) {
        await p.pc.removeTrack(snd).catchError((_) => false);
      }
      p.camSenders.clear();
      _renegotiate(p);
    }
    for (final t in s.getTracks()) {
      await t.stop();
    }
    await _dropRenderer('cam$myId');
    sendState();
    notifyListeners();
    Sfx.play('mute');
  }

  // ---- chia sẻ màn hình
  /// Giới hạn theo gói công ty (máy chủ gửi trong company.share): Miễn phí 720p 30 · Khởi nghiệp 1080p 30 · Doanh nghiệp, Cao cấp 2K 60.
  (int, int) get shareLimit {
    final s = store.company['share'];
    return s is Map ? ((s['h'] ?? 720) as int, (s['fps'] ?? 30) as int) : (720, 30);
  }

  static String planFor(int h, int fps) => h > 1080 || fps > 30 ? 'Doanh nghiệp' : h > 720 ? 'Khởi nghiệp' : 'Miễn phí';

  /// Chiều cao thật của màn hình lớn nhất (cạnh ngắn, điểm ảnh thật); 0 = không biết. Chọn mức cao hơn thì vẫn chỉ ra ngần này.
  static int get screenH => WidgetsBinding.instance.platformDispatcher.displays.fold(0, (m, d) => math.max(m, math.min(d.size.width, d.size.height).round()));

  /// "1080p", "2K", "4K" cho chiều cao màn hình.
  static String screenLabel(int h) => h >= 2160
      ? '4K'
      : h >= 1440
      ? '2K'
      : '${h}p';

  /// Mức phân giải dùng được trên màn hình này (720p luôn được).
  static bool fitsScreen(int res) => res == 720 || screenH == 0 || res <= screenH;

  /// Mức đã chọn lần trước (khoá voice.shareRes / voice.shareFps) bị gói công ty hạ xuống thì báo, không hạ âm thầm.
  String? get shareCapNote {
    final (lh, lf) = shareLimit;
    final r = _prefs?.getInt('voice.shareRes') ?? 1080, f = _prefs?.getInt('voice.shareFps') ?? 30;
    if (r <= lh && f <= lf) return null;
    return 'Gói ${store.company['planName'] ?? 'hiện tại'} chỉ cho tối đa ${ShareQ.sizes[lh]?.$3 ?? '${lh}p'} $lf hình/giây, nên ${ShareQ.sizes[r]?.$3 ?? '${r}p'} $f đã hạ xuống mức này.';
  }

  /// Mặc định 1080p 30; không vượt gói công ty và màn hình thật.
  ShareQ shareCfg([int? res, int? fps, String? hint]) {
    final (lh, lf) = shareLimit;
    var r = ShareQ.sizes.containsKey(res ?? _prefs?.getInt('voice.shareRes')) ? (res ?? _prefs!.getInt('voice.shareRes')!) : 1080;
    if (r > lh) r = lh;
    while (r > 720 && !fitsScreen(r)) {
      r = ShareQ.sizes.keys.lastWhere((k) => k < r);
    }
    var f = ShareQ.rates.contains(fps ?? _prefs?.getInt('voice.shareFps')) ? (fps ?? _prefs!.getInt('voice.shareFps')!) : 30;
    if (f > lf) f = lf;
    return ShareQ(r, f, (hint ?? _prefs?.getString('voice.shareHint')) == 'motion' ? 'motion' : 'text');
  }

  bool get shareAudio => _prefs?.getBool('voice.shareAudio') ?? true;
  set shareAudio(bool v) {
    _prefs?.setBool('voice.shareAudio', v);
    notifyListeners();
  }

  /// Được chia sẻ không: phòng họp chỉ người phát biểu, và chỉ chủ trì nếu chủ trì bật "chỉ chủ trì chia sẻ".
  String? shareBlocked() {
    if (!canShareScreen) return 'Chia sẻ màn hình trên iPhone / iPad chưa có trong app. Dùng máy tính hoặc Android để chia sẻ.';
    if (!amSpeaker) return 'Trong phòng họp, chỉ người đang phát biểu mới chia sẻ màn hình được';
    if (isMeeting(chId) && cfgOf(chId)['hostShare'] == true && !amHost) return 'Người chủ trì đang đặt chỉ chủ trì được chia sẻ màn hình';
    return null;
  }

  bool get desktopPicker => Platform.isWindows || Platform.isMacOS || Platform.isLinux;
  Future<List<DesktopCapturerSource>> screenSources() => desktopCapturer.getSources(types: [SourceType.Screen, SourceType.Window], thumbnailSize: ThumbnailSize(320, 180));

  /// Bắt đầu chia sẻ (máy tính: [source] chọn từ screenSources; Android: hệ thống tự hỏi).
  Future<void> startScreen(ShareQ q, {DesktopCapturerSource? source}) async {
    if (chId == null) return;
    final no = shareBlocked();
    if (no != null) return toast(no);
    if (screen != null) return changeScreenQuality(q);
    _prefs?.setInt('voice.shareRes', q.res);
    _prefs?.setInt('voice.shareFps', q.fps);
    _prefs?.setString('voice.shareHint', q.hint);
    MediaStream s;
    try {
      if (Platform.isAndroid) {
        if (!await Helper.requestCapturePermission()) return;
        await _screenCh.invokeMethod('start'); // Android 10+: phải có dịch vụ chạy nền loại mediaProjection
        s = await navigator.mediaDevices.getDisplayMedia({'video': true, 'audio': false});
      } else {
        s = await navigator.mediaDevices.getDisplayMedia({
          'video': {
            if (source != null) 'deviceId': {'exact': source.id},
            'mandatory': {'frameRate': q.fps.toDouble()},
          },
          'audio': shareAudio,
        });
      }
    } catch (e) {
      if (Platform.isAndroid) _screenCh.invokeMethod('stop').catchError((_) => null);
      return toast('Không chia sẻ được màn hình: $e');
    }
    if (chId == null) {
      for (final t in s.getTracks()) {
        await t.stop();
      }
      return;
    }
    shareQ = q;
    screen = s;
    s.getVideoTracks().firstOrNull?.onEnded = stopScreen;
    for (final p in peers.values) {
      for (final t in s.getTracks()) {
        final snd = await p.pc.addTrack(t, s);
        p.screenSenders.add(snd);
        _tune(snd, q);
      }
      _renegotiate(p);
    }
    sendState();
    notifyListeners();
    Sfx.play('screen');
  }

  Future<void> changeScreenQuality(ShareQ q) async {
    if (screen == null) return;
    shareQ = q;
    _prefs?.setInt('voice.shareRes', q.res);
    _prefs?.setInt('voice.shareFps', q.fps);
    _prefs?.setString('voice.shareHint', q.hint);
    for (final p in peers.values) {
      for (final snd in p.screenSenders) {
        await _tune(snd, q);
      }
    }
    sstat.remove(myId);
    toast('Đã chuyển sang ${q.sub}');
    notifyListeners();
  }

  // Giới hạn Mbps, số hình/giây và độ phân giải cho luồng màn hình gửi tới một người.
  Future<void> _tune(RTCRtpSender snd, ShareQ q) async {
    try {
      final prm = snd.parameters;
      if (prm.encodings == null || prm.encodings!.isEmpty) prm.encodings = [RTCRtpEncoding()];
      final e = prm.encodings!.first;
      if (snd.track?.kind == 'audio') {
        e.maxBitrate = 128000; // âm thanh máy: nhạc, video cần nhiều hơn giọng nói
      } else {
        e.maxBitrate = (q.mbps * 1e6).round();
        e.maxFramerate = q.fps;
        // Máy tính chụp đúng độ phân giải gốc; thu nhỏ về mức đã chọn (màn 4K, chọn 1080p: chia 2).
        final h = (snd.track?.getSettings()['height'] as num?)?.toDouble();
        e.scaleResolutionDownBy = h != null && h > q.h ? h / q.h : 1.0;
        prm.degradationPreference = q.hint == 'motion' ? RTCDegradationPreference.MAINTAIN_FRAMERATE : RTCDegradationPreference.MAINTAIN_RESOLUTION;
      }
      await snd.setParameters(prm);
    } catch (_) {
      // chưa thương lượng xong: áp lại khi kết nối ổn định (onSignalingState)
    }
  }

  Future<void> stopScreen() async {
    final s = screen;
    if (s == null) return;
    screen = null;
    shareQ = null;
    for (final p in peers.values) {
      for (final snd in p.screenSenders) {
        await p.pc.removeTrack(snd).catchError((_) => false);
      }
      p.screenSenders.clear();
      _renegotiate(p);
    }
    for (final t in s.getTracks()) {
      await t.stop();
    }
    if (Platform.isAndroid) _screenCh.invokeMethod('stop').catchError((_) => null);
    sstat.remove(myId);
    await _dropRenderer('scr$myId');
    sendState();
    notifyListeners();
    Sfx.play('screenOff');
  }

  // ---- phòng họp: giơ tay, điều hành
  void raiseHand() {
    final up = ((member(myId)?['hand'] ?? 0) as num) == 0;
    store.wsSend({'type': 'voice-hand', 'up': up});
    Sfx.play(up ? 'peer' : 'peerLeft');
    if (up) toast('Đã giơ tay. Chờ người chủ trì cho phép phát biểu.');
  }

  /// allow | deny | revoke | mute | kick (một người) · muteall | allowall | lowerall (cả phòng)
  void mod(String action, [int? userId]) => store.wsSend({'type': 'voice-mod', 'action': action, 'userId': ?userId});
  void setCfg(String k, bool v) => store.wsSend({'type': 'voice-mod', 'action': 'cfg', 'cfg': {k: v}});

  // ---- thiết bị (Cài đặt)
  Future<List<MediaDeviceInfo>> devices() => navigator.mediaDevices.enumerateDevices();
  String? pref(String k) => _prefs?.getString('voice.$k');

  Future<void> setMic(String? deviceId) async {
    deviceId == null ? await _prefs?.remove('voice.mic') : await _prefs?.setString('voice.mic', deviceId);
    if (chId == null || noMic) return notifyListeners();
    final MediaStream s;
    try {
      s = await navigator.mediaDevices.getUserMedia(_micConstraints());
    } catch (e) {
      return toast(_micError(e));
    }
    final t = s.getAudioTracks().first;
    for (final p in peers.values) {
      for (final snd in await p.pc.getSenders()) {
        if (snd.track?.kind == 'audio' && !p.screenSenders.contains(snd)) await snd.replaceTrack(t).catchError((_) {});
      }
    }
    for (final x in local?.getTracks() ?? <MediaStreamTrack>[]) {
      await x.stop();
    }
    local = s;
    _applyMute();
    notifyListeners();
  }

  Future<void> setCam(String? deviceId) async {
    deviceId == null ? await _prefs?.remove('voice.cam') : await _prefs?.setString('voice.cam', deviceId);
    if (cam == null) return notifyListeners();
    await stopCam();
    await toggleCam();
  }

  Future<void> setSpeaker(String? deviceId) async {
    deviceId == null ? await _prefs?.remove('voice.spk') : await _prefs?.setString('voice.spk', deviceId);
    if (deviceId != null) await Helper.selectAudioOutput(deviceId).catchError((_) {});
    notifyListeners();
  }

  // ---- hình: mỗi luồng (camera / màn hình) một bộ vẽ, giữ qua các lần vẽ lại
  MediaStream? camOf(int uid) {
    if (uid == myId) return cam;
    final r = member(uid);
    return r?['video'] == true && r?['camId'] != null ? peers[uid]?.vids[r!['camId']] : null;
  }

  MediaStream? screenOf(int uid) {
    if (uid == myId) return screen;
    final r = member(uid);
    return r?['screen'] == true && r?['screenId'] != null ? peers[uid]?.vids[r!['screenId']] : null;
  }

  /// Bộ vẽ đã sẵn sàng cho [key] (`cam<uid>` / `scr<uid>`), null khi chưa có hình.
  RTCVideoRenderer? renderer(String key, MediaStream? s) {
    if (s == null) return null;
    var r = _rend[key];
    if (r == null) {
      final nr = r = RTCVideoRenderer();
      _rend[key] = nr;
      nr.initialize().then((_) {
        if (_rend[key] != nr) return;
        nr.srcObject = s;
        notifyListeners();
      });
      return null;
    }
    if (r.textureId == null) return null;
    if (r.srcObject?.id != s.id) r.srcObject = s;
    return r;
  }

  Future<void> _dropRenderer(String key) async {
    final r = _rend.remove(key);
    if (r == null) return;
    r.srcObject = null;
    await r.dispose();
  }

  // ---- ai đang nói (mức âm từ getStats, ~200ms) + số liệu màn hình chia sẻ (mỗi giây)
  Future<void> _statsTick() async {
    if (_ticking || chId == null) return;
    _ticking = true;
    try {
      final full = ++_n % 5 == 0;
      final now = DateTime.now();
      final micId = local?.getAudioTracks().firstOrNull?.id;
      final scrId = screen?.getVideoTracks().firstOrNull?.id;
      var out = (0, 0.0, 0, 0, '', 0); // bytes, fps, w, h, lý do giới hạn, số người xem
      var myLevel = 0.0;
      for (final p in peers.values.toList()) {
        final List<StatsReport> reps;
        try {
          reps = await p.pc.getStats();
        } catch (_) {
          continue;
        }
        final byId = {for (final r in reps) r.id: r.values};
        final scrTrack = screenOf(p.uid)?.getVideoTracks().firstOrNull?.id;
        var level = 0.0;
        for (final r in reps) {
          final v = r.values;
          final kind = v['kind'] ?? v['mediaType'];
          if (r.type == 'inbound-rtp' && kind == 'audio') {
            final tid = v['trackIdentifier'];
            final scrAudio = p.auds.entries.any((e) => _isScreenStream(p, e.key) && e.value.any((t) => t.id == tid));
            if (!scrAudio) level = math.max(level, ((v['audioLevel'] ?? 0) as num).toDouble());
          } else if (r.type == 'media-source' && kind == 'audio' && v['trackIdentifier'] == micId) {
            myLevel = math.max(myLevel, ((v['audioLevel'] ?? 0) as num).toDouble());
          } else if (full && r.type == 'inbound-rtp' && kind == 'video' && scrTrack != null && v['trackIdentifier'] == scrTrack) {
            final b = ((v['bytesReceived'] ?? 0) as num).toInt();
            final fps = ((v['framesPerSecond'] ?? 0) as num).toDouble();
            sstat[p.uid] = '${v['frameWidth'] ?? 0}×${v['frameHeight'] ?? 0} · ${fps.round()} hình/giây · ${_mbps('in${p.uid}', b, now)} Mbps${_codec(byId, v)}';
            fps < 15 ? sstatWarn.add(p.uid) : sstatWarn.remove(p.uid);
          } else if (full && r.type == 'outbound-rtp' && kind == 'video' && scrId != null && byId[v['mediaSourceId']]?['trackIdentifier'] == scrId) {
            final lim = '${v['qualityLimitationReason'] ?? 'none'}';
            out = (
              out.$1 + ((v['bytesSent'] ?? 0) as num).toInt(),
              math.max(out.$2, ((v['framesPerSecond'] ?? 0) as num).toDouble()),
              math.max(out.$3, ((v['frameWidth'] ?? 0) as num).toInt()),
              math.max(out.$4, ((v['frameHeight'] ?? 0) as num).toInt()),
              lim != 'none' ? lim : out.$5,
              out.$6 + 1,
            );
          }
        }
        _speak(p.uid, level, now);
      }
      _speak(myId, muted || deafened || noMic ? 0 : myLevel, now);
      if (full && screen != null) {
        const why = {'bandwidth': 'mạng tải lên', 'cpu': 'máy (CPU)', 'other': 'khác'};
        final cap = screen!.getVideoTracks().firstOrNull?.getSettings() ?? const {};
        sstat[myId] = out.$6 == 0
            // chưa ai xem: vẫn báo khung hình thật đang chụp
            ? '${cap['width'] ?? '?'}×${cap['height'] ?? '?'}${cap['frameRate'] is num ? ' · ${(cap['frameRate'] as num).round()} hình/giây' : ''} · chưa có ai xem'
            : '${out.$3}×${out.$4} · ${out.$2.round()} hình/giây · ${_mbps('out', out.$1, now)} Mbps tới ${out.$6} người${out.$5.isEmpty ? '' : ' · bị giới hạn bởi ${why[out.$5] ?? out.$5}'}';
        out.$5.isEmpty ? sstatWarn.remove(myId) : sstatWarn.add(myId);
      }
      if (full) notifyListeners();
    } finally {
      _ticking = false;
    }
  }

  String _codec(Map<dynamic, Map> byId, Map v) {
    final c = '${byId[v['codecId']]?['mimeType'] ?? ''}'.replaceFirst('video/', '');
    return c.isEmpty ? '' : ' · $c';
  }

  String _mbps(String k, int bytes, DateTime now) {
    final prev = _bytes[k];
    _bytes[k] = (bytes, now);
    if (prev == null || prev.$1 > bytes) return '0.0';
    final s = now.difference(prev.$2).inMilliseconds / 1000;
    return s <= 0 ? '0.0' : ((bytes - prev.$1) * 8 / s / 1e6).toStringAsFixed(1);
  }

  void _speak(int uid, double level, DateTime now) {
    if (level > 0.04) _speakUntil[uid] = now.add(const Duration(milliseconds: 350));
    final on = (_speakUntil[uid] ?? now).isAfter(now);
    if (on != speaking.contains(uid)) {
      on ? speaking.add(uid) : speaking.remove(uid);
      notifyListeners();
    }
  }

  bool _disposed = false;
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    leave();
    _ring?.cancel();
    _incT?.cancel();
    _disposed = true;
    _sub?.cancel();
    store.removeListener(_onStore);
    _msgs.close();
    super.dispose();
  }
}
