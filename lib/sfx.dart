import 'dart:async';
import 'dart:io' show Platform;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Âm thanh hệ thống, giống sfx() của web: 3 bộ âm (bex, soft, retro), tệp dựng sẵn bằng tool/gen_sfx.dart.
/// Đọc cài đặt `vol` (0–100) và `sfxTheme`; đang tắt loa thì chỉ còn tiếng bật/tắt mic, loa.
class Sfx {
  /// Tên hiện ở Cài đặt → nút nghe thử (SFX_NAMES của web).
  static const names = {
    'join': 'Vào phòng thoại', 'leave': 'Rời phòng', 'peer': 'Có người vào', 'msg': 'Tin nhắn kênh', 'dm': 'Tin nhắn riêng', 'mute': 'Tắt micro', //
    'unmute': 'Bật micro', 'deafen': 'Tắt loa', 'screen': 'Chia sẻ màn hình', 'remind': 'Nhắc lịch', 'success': 'Hoàn thành',
  };
  static const kinds = {'join', 'leave', 'peer', 'peerLeft', 'msg', 'dm', 'mute', 'unmute', 'deafen', 'undeafen', 'screen', 'screenOff', 'remind', 'done', 'success', 'error', 'rec'};
  static const _deafOk = {'mute', 'unmute', 'deafen', 'undeafen'};

  /// Phòng thoại cho biết đang tắt loa / đang trong phòng (Voice gán lúc tạo).
  static bool Function() deafened = () => false;
  static bool Function() inCall = () => false;

  /// Kiểm thử: thay việc phát bằng ghi lại loại âm.
  @visibleForTesting
  static void Function(String kind, double volume, String theme)? onPlay;

  static SharedPreferences? _p;

  /// [force]: phát kể cả khi âm lượng 0 hoặc đang tắt loa (nút nghe thử, chuông gọi…), như web.
  /// [ifPref]: chỉ phát khi công tắc cài đặt này đang bật (mặc định bật), vd. `sound`, `voice.joinTone`.
  static Future<void> play(String kind, {bool force = false, String? ifPref}) async {
    if (!kinds.contains(kind)) return;
    final p = _p ??= await SharedPreferences.getInstance();
    if (ifPref != null && p.getBool(ifPref) == false) return;
    final vol = p.getInt('vol') ?? 70;
    if (!force && (vol <= 0 || (deafened() && !_deafOk.contains(kind)))) return;
    final theme = const {'bex', 'soft', 'retro'}.contains(p.getString('sfxTheme')) ? p.getString('sfxTheme')! : 'bex';
    if (onPlay != null) return onPlay!(kind, vol / 100, theme);
    if (Platform.environment.containsKey('FLUTTER_TEST')) return; // kiểm thử không có loa / plugin âm thanh
    final player = AudioPlayer();
    try {
      await player.play(AssetSource('sfx/${theme}_$kind.wav'), volume: vol / 100, ctx: _ctx());
      await player.onPlayerComplete.first.timeout(const Duration(seconds: 4));
    } catch (_) {
      // không phát được (máy không có loa, thiếu tệp): bỏ qua, âm báo không được làm hỏng app
    } finally {
      player.dispose().catchError((_) {});
    }
  }

  /// Điện thoại: không giành loa của ứng dụng khác; đang gọi thì phát chung đường với cuộc gọi để không phá micro, loa ngoài.
  /// shortcut: chưa thử trên máy thật Android / iPhone khi đang trong phòng thoại; nếu tiếng gọi bị ngắt sau âm báo thì bỏ âm báo lúc đang gọi trên điện thoại.
  static AudioContext? _ctx() {
    if (defaultTargetPlatform != TargetPlatform.android && defaultTargetPlatform != TargetPlatform.iOS) return null;
    final call = inCall();
    return AudioContext(
      android: AudioContextAndroid(
        isSpeakerphoneOn: call,
        audioMode: call ? AndroidAudioMode.inCommunication : AndroidAudioMode.normal,
        contentType: AndroidContentType.sonification,
        usageType: call ? AndroidUsageType.voiceCommunication : AndroidUsageType.notificationEvent,
        audioFocus: AndroidAudioFocus.none,
      ),
      iOS: AudioContextIOS(
        category: call ? AVAudioSessionCategory.playAndRecord : AVAudioSessionCategory.playback,
        options: {AVAudioSessionOptions.mixWithOthers, if (call) AVAudioSessionOptions.defaultToSpeaker, if (call) AVAudioSessionOptions.allowBluetooth},
      ),
    );
  }
}
