import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart' show DesktopCapturerSource, MediaDeviceInfo, RTCVideoRenderer, RTCVideoView, RTCVideoViewObjectFit, SourceType;
import 'package:material_ui/material_ui.dart';

import '../store.dart';
import '../theme.dart';
import '../voice.dart';
import 'common.dart';
import 'profile.dart';

const _warn = Color(0xFFE0884F);
const _live = Color(0xFFE5484D);

/// Hiện các câu báo của phòng thoại (bị tắt mic, được phát biểu…) bằng SnackBar, ở bất kỳ mục nào.
class VoiceToasts extends StatefulWidget {
  const VoiceToasts(this.voice, {super.key, required this.child});
  final Voice voice;
  final Widget child;
  @override
  State<VoiceToasts> createState() => _VoiceToastsState();
}

class _VoiceToastsState extends State<VoiceToasts> {
  final _subs = <StreamSubscription>[];
  OverlayEntry? _call;
  Voice get v => widget.voice;

  void _snack(String m, [int ms = 4000]) {
    if (mounted) ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(m), duration: Duration(milliseconds: ms)));
  }

  @override
  void initState() {
    super.initState();
    _subs
      ..add(v.messages.listen(_snack))
      ..add(v.store.toasts.listen((t) => _snack(t.$1, t.$2))); // câu báo chung: việc, đơn, tuyển dụng, nhắc lịch…
    v.addListener(_syncCall);
  }

  /// Hộp cuộc gọi đến nằm trên mọi màn hình (lớp phủ gốc), như callbox của web.
  void _syncCall() {
    if (v.incoming == null) {
      _call?.remove();
      _call = null;
    } else if (_call == null && mounted) {
      _call = OverlayEntry(builder: (_) => IncomingCallBox(v, onAnswer: _answer));
      Overlay.of(context, rootOverlay: true).insert(_call!);
    }
  }

  Future<void> _answer(String how) async {
    final id = v.incoming?['threadId'];
    await v.answer(how);
    if (how != 'no' && mounted && v.chId == 'dm:$id') openVoiceStage(context, v.store, v, 'dm:$id');
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    v.removeListener(_syncCall);
    _call?.remove();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Mở màn hình phòng thoại / cuộc gọi: máy tính trong mục, điện thoại một trang riêng (như home.dart).
void openVoiceStage(BuildContext context, Store store, Voice voice, Object id) {
  voice.open(id);
  if (MediaQuery.sizeOf(context).width >= 760) {
    store.go('voice');
  } else {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => Scaffold(body: SafeArea(child: VoiceStage(store, voice, showBack: true)))));
  }
}

/// Gọi trong tin nhắn riêng rồi mở màn hình cuộc gọi. [joinOnly]: tham gia cuộc gọi đang có, không đổ chuông.
Future<void> callFromUi(BuildContext context, Store store, Voice voice, int threadId, {bool video = false, bool joinOnly = false}) async {
  await voice.startCall(threadId, video: video, joinOnly: joinOnly);
  if (context.mounted && voice.chId == 'dm:$threadId') openVoiceStage(context, store, voice, 'dm:$threadId');
}

/// Nút "Gọi thoại" / "Gọi video" ở đầu cuộc trò chuyện riêng (web: renderDm).
class CallButtons extends StatelessWidget {
  const CallButtons(this.store, this.voice, this.threadId, {super.key});
  final Store store;
  final Voice voice;
  final int threadId;
  @override
  Widget build(BuildContext context) {
    final t = store.dmOf('d:$threadId');
    if (t == null || !t.canSend) return const SizedBox.shrink();
    return Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(tooltip: 'Gọi thoại', onPressed: () => callFromUi(context, store, voice, threadId), icon: const Icon(Icons.call_outlined)),
      IconButton(tooltip: 'Gọi video', onPressed: () => callFromUi(context, store, voice, threadId, video: true), icon: const Icon(Icons.videocam_outlined)),
    ]);
  }
}

/// Dải "đang trong cuộc gọi" dưới đầu cuộc trò chuyện riêng (web: .callbar).
class DmCallBar extends StatelessWidget {
  const DmCallBar(this.store, this.voice, this.threadId, {super.key});
  final Store store;
  final Voice voice;
  final int threadId;
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: voice,
      builder: (context, _) {
        final room = 'dm:$threadId';
        if (voice.rosterOf(room).isEmpty) return const SizedBox.shrink();
        final n = context.neo;
        final inCall = voice.chId == room;
        return Container(
          margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(color: n.good.withValues(alpha: .14), borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            Icon(Icons.call, size: 16, color: n.good),
            const SizedBox(width: 10),
            Expanded(child: Text(inCall ? 'Bạn đang trong cuộc gọi' : '${voice.nameOf(room)} đang chờ trong cuộc gọi', style: TextStyle(color: n.good, fontWeight: FontWeight.w700, fontSize: 14))),
            FilledButton(
              onPressed: () => inCall ? openVoiceStage(context, store, voice, room) : callFromUi(context, store, voice, threadId, joinOnly: true),
              child: Text(inCall ? 'Mở cuộc gọi' : 'Tham gia'),
            ),
          ]),
        );
      },
    );
  }
}

/// Hộp cuộc gọi đến: ảnh, tên, Từ chối / Nghe / Nghe bằng video (web: callbox).
class IncomingCallBox extends StatelessWidget {
  const IncomingCallBox(this.voice, {super.key, required this.onAnswer});
  final Voice voice;
  final void Function(String how) onAnswer;
  @override
  Widget build(BuildContext context) {
    final m = voice.incoming;
    if (m == null) return const SizedBox.shrink();
    final n = context.neo;
    final narrow = MediaQuery.sizeOf(context).width < 760;
    final video = m['video'] == true;
    final t = voice.store.dmOf('d:${m['threadId']}');
    final u = t != null ? User(t.other) : voice.store.userById(m['from'] as int);
    Widget btn(String how, IconData ic, Color c, String label) => Semantics(
      button: true,
      label: label,
      child: Material(
        color: c,
        shape: const CircleBorder(),
        child: InkWell(customBorder: const CircleBorder(), onTap: () => onAnswer(how), child: Padding(padding: const EdgeInsets.all(14), child: Icon(ic, color: Colors.white, size: 22))),
      ),
    );
    return Positioned(
      right: narrow ? 12 : 24,
      left: narrow ? 12 : null,
      bottom: narrow ? 76 : 24,
      width: narrow ? null : 300,
      child: Material(
        color: n.card,
        elevation: 16,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: n.line)),
        child: Semantics(
          label: 'Cuộc gọi đến',
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DecoratedBox(
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: n.good, width: 3)),
                child: Padding(padding: const EdgeInsets.all(3), child: Avatar(voice.store, u, size: 76)),
              ),
              const SizedBox(height: 10),
              Text(u.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800), textAlign: TextAlign.center),
              Text('đang gọi ${video ? 'video' : 'thoại'} cho bạn…', style: TextStyle(color: n.mut)),
              const SizedBox(height: 16),
              Row(mainAxisAlignment: MainAxisAlignment.center, spacing: 18, children: [
                btn('no', Icons.call_end, n.bad, 'Từ chối'),
                btn('audio', Icons.call, n.good, 'Nghe'),
                if (video) btn('video', Icons.videocam, n.good, 'Nghe bằng video'),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

IconData _roomIcon(Voice v, Object? id) => v.isMeeting(id) ? Icons.co_present_outlined : Icons.volume_up_outlined;

/// Một phòng thoại trong danh sách kênh: tên, số người, và những người đang ở trong (giống web `chanButton`).
class VoiceChannelTile extends StatelessWidget {
  const VoiceChannelTile(this.store, this.voice, this.ch, {super.key, required this.onOpen});
  final Store store;
  final Voice voice;
  final Channel ch;
  final VoidCallback onOpen;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final count = voice.rosterOf(ch.id).length;
    final joined = voice.chId == ch.id;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Material(
        color: voice.viewing == ch.id && MediaQuery.sizeOf(context).width >= 760 && store.section == 'voice' ? n.card2 : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onOpen,
          child: Tooltip(
            message: '${voice.isMeeting(ch.id) ? 'Phòng họp có chủ trì' : 'Phòng thoại'}${joined ? '' : ' · bấm để vào'}',
            waitDuration: const Duration(milliseconds: 600),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Row(children: [
                Icon(_roomIcon(voice, ch.id), size: 18, color: joined ? n.good : n.faint),
                const SizedBox(width: 8),
                Expanded(child: Text(ch.name, overflow: TextOverflow.ellipsis, style: TextStyle(color: joined ? n.tx : n.mut, fontWeight: joined ? FontWeight.w700 : FontWeight.w500))),
                if (count > 0) Text('$count/${voice.maxPeople}', style: TextStyle(color: n.faint, fontSize: 11, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
        ),
      ),
      VoiceRoster(store, voice, ch.id),
    ]);
  }
}

/// Người đang ở trong một phòng thoại, hiện ngay dưới tên phòng (giống web `vuRow`).
class VoiceRoster extends StatelessWidget {
  const VoiceRoster(this.store, this.voice, this.channelId, {super.key});
  final Store store;
  final Voice voice;
  final Object channelId;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final list = voice.rosterOf(channelId);
    if (list.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(left: 28, bottom: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final v in list)
          Builder(builder: (context) {
            final uid = v['userId'] as int;
            final u = store.userById(uid);
            final mine = uid == voice.myId && voice.chId != null;
            final listener = v['speaker'] == false;
            final deaf = mine ? voice.deafened : v['deafened'] == true;
            final muted = listener ? false : (mine ? voice.muted || voice.deafened || voice.noMic : v['muted'] == true);
            final talking = voice.chId == channelId && voice.speaking.contains(uid);
            final tip = '${u.name}${v['screen'] == true ? ' · đang chia sẻ màn hình' : ''}${deaf ? ' · đã tắt âm thanh' : muted ? ' · đã tắt micro' : ''}';
            return Opacity(
              opacity: listener ? .65 : 1,
              child: GestureDetector(
                onSecondaryTap: () => showVoiceUserMenu(context, store, voice, uid),
                onLongPress: () => showVoiceUserMenu(context, store, voice, uid),
                child: Tooltip(
                  message: tip,
                  waitDuration: const Duration(milliseconds: 600),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 4),
                    child: Row(children: [
                      Container(
                        padding: const EdgeInsets.all(1.5),
                        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: talking ? n.good : Colors.transparent, width: 2)),
                        child: Avatar(store, u, size: 20),
                      ),
                      const SizedBox(width: 6),
                      Expanded(child: Text(u.name, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: talking ? n.tx : n.mut))),
                      if (v['host'] == true) Icon(Icons.gavel, size: 13, color: n.faint),
                      if (((v['hand'] ?? 0) as num) > 0) const Icon(Icons.front_hand, size: 13, color: _warn),
                      if (v['screen'] == true) const _LiveDot(),
                      if (deaf)
                        Icon(Icons.headset_off, size: 13, color: n.bad)
                      else if (muted)
                        Icon(Icons.mic_off, size: 13, color: n.bad),
                    ]),
                  ),
                ),
              ),
            );
          }),
      ]),
    );
  }
}

class _LiveDot extends StatelessWidget {
  const _LiveDot();
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(horizontal: 2),
    padding: const EdgeInsets.all(2),
    decoration: const BoxDecoration(color: _live, shape: BoxShape.circle),
    child: const Icon(Icons.screen_share, size: 9, color: Colors.white),
  );
}

/// Khung nhỏ cuối cột kênh khi đang ở trong phòng: trạng thái, tên phòng, mic / loa / camera / chia sẻ / rời.
class VoicePanel extends StatelessWidget {
  const VoicePanel(this.store, this.voice, {super.key, required this.onOpen});
  final Store store;
  final Voice voice;
  final VoidCallback onOpen; // mở màn hình phòng đang ở
  @override
  Widget build(BuildContext context) {
    final v = voice;
    if (v.chId == null) return const SizedBox.shrink();
    final n = context.neo;
    final failed = v.failed;
    final pending = v.pending;
    final color = pending || failed > 0 ? _warn : n.good;
    final label = pending ? 'Đang kết nối…' : failed > 0 ? 'Chưa nối được $failed người' : 'Đã kết nối thoại';
    final muted = v.muted || v.deafened || v.noMic;
    Widget ib(IconData ic, String tip, VoidCallback f, {bool on = false, bool bad = false}) => IconButton(
      tooltip: tip,
      visualDensity: VisualDensity.compact,
      iconSize: 19,
      onPressed: f,
      style: IconButton.styleFrom(backgroundColor: on ? n.acc.withValues(alpha: .16) : null),
      icon: Icon(ic, color: bad ? n.bad : (on ? n.acct : n.mut)),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      decoration: BoxDecoration(color: n.card, border: Border(top: BorderSide(color: color.withValues(alpha: .6), width: 2))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.signal_cellular_alt, size: 16, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Tooltip(
              message: failed > 0 ? 'Không nối thẳng được tới máy của người đó (thường do khác mạng, NAT chặt). Quản lý nền tảng cài TURN để sửa.' : '',
              child: Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 13)),
            ),
          ),
          ib(Icons.call_end, 'Rời phòng thoại', () => v.leave(), bad: true),
        ]),
        InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.only(left: 22, bottom: 4),
            child: Text('${v.nameOf(v.chId)} / ${v.scopeOf(v.chId)}', overflow: TextOverflow.ellipsis, style: TextStyle(color: n.mut, fontSize: 12)),
          ),
        ),
        Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          v.amSpeaker ? ib(muted ? Icons.mic_off : Icons.mic, muted ? 'Bật micro' : 'Tắt micro', v.toggleMute, bad: muted) : ib(Icons.front_hand, 'Giơ tay', v.raiseHand),
          ib(v.deafened ? Icons.headset_off : Icons.headset, v.deafened ? 'Bật âm thanh' : 'Tắt âm thanh', v.toggleDeafen, bad: v.deafened),
          ib(v.cam != null ? Icons.videocam : Icons.videocam_off, v.cam != null ? 'Tắt camera' : 'Bật camera', v.toggleCam, on: v.cam != null),
          ib(Icons.screen_share, v.screen != null ? 'Đổi chất lượng hoặc dừng chia sẻ' : 'Chia sẻ màn hình', () => openShareMenu(context, store, voice), on: v.screen != null),
        ]),
      ]),
    );
  }
}

/// Màn hình phòng thoại: phòng chờ khi chưa vào, khung từng người + màn hình chia sẻ + thanh điều khiển khi đã vào.
class VoiceStage extends StatelessWidget {
  const VoiceStage(this.store, this.voice, {super.key, this.showBack = false});
  final Store store;
  final Voice voice;
  final bool showBack;
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([store, voice]),
      builder: (context, _) {
        final n = context.neo;
        final id = voice.viewing ?? voice.chId;
        if (id == null) return Center(child: Text('Chọn một phòng thoại ở danh sách kênh', style: TextStyle(color: n.mut)));
        final inRoom = voice.chId == id;
        final meet = voice.isMeeting(id);
        final count = voice.rosterOf(id).length;
        final dm = id is String;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: EdgeInsets.fromLTRB(showBack ? 4 : 20, 12, 20, 12),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: n.line))),
            child: Row(children: [
              if (showBack) IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.arrow_back)),
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: (meet ? _warn : n.good).withValues(alpha: .16), borderRadius: BorderRadius.circular(10)),
                child: Icon(_roomIcon(voice, id), color: meet ? _warn : n.good, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(child: Text(dm ? 'Cuộc gọi với ${voice.nameOf(id)}' : voice.nameOf(id), overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18))),
                    if (meet) ...[const SizedBox(width: 8), _Chip('Phòng họp', _warn)],
                  ]),
                  Text('${voice.scopeOf(id)} · $count/${voice.maxPeople} người${inRoom ? ' · chạm đúp vào khung hình để xem toàn màn hình' : ''}', overflow: TextOverflow.ellipsis, style: TextStyle(color: n.mut, fontSize: 12)),
                ]),
              ),
            ]),
          ),
          Expanded(child: inRoom ? _Room(store, voice, id) : _Lobby(store, voice, id)),
          if (inRoom) _Dock(store, voice, id),
        ]);
      },
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.text, this.color, {this.icon});
  final String text;
  final Color color;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(color: color.withValues(alpha: .9), borderRadius: BorderRadius.circular(6)),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      if (icon != null) ...[Icon(icon, size: 12, color: Colors.white), const SizedBox(width: 3)],
      Text(text, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
    ]),
  );
}

class _Lobby extends StatelessWidget {
  const _Lobby(this.store, this.voice, this.id);
  final Store store;
  final Voice voice;
  final Object id;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final roster = voice.rosterOf(id);
    final meet = voice.isMeeting(id);
    final host = voice.channel(id)?.j['canHost'] == true;
    if (id case final String room) {
      // cuộc gọi riêng chưa vào: giống web (đang chờ / đã kết thúc, gọi lại, gọi video, về tin nhắn)
      final tid = int.parse(room.substring(3));
      final t = store.dmOf('d:$tid');
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Avatar(store, t != null ? User(t.other) : User({'id': 0, 'name': voice.nameOf(id)}), size: 76),
            const SizedBox(height: 14),
            Text(voice.nameOf(id), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 22), textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Text(roster.isNotEmpty ? 'Đang chờ trong cuộc gọi' : 'Cuộc gọi đã kết thúc', style: TextStyle(color: n.mut)),
            const SizedBox(height: 20),
            Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: [
              FilledButton.icon(onPressed: () => voice.startCall(tid), icon: const Icon(Icons.call), label: Text(roster.isNotEmpty ? 'Tham gia' : 'Gọi lại')),
              OutlinedButton.icon(onPressed: () => voice.startCall(tid, video: true), icon: const Icon(Icons.videocam_outlined), label: const Text('Gọi video')),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(context).maybePop();
                  store.go('chat');
                  store.open('d:$tid');
                },
                icon: const Icon(Icons.chat_bubble_outline),
                label: const Text('Về tin nhắn'),
              ),
            ]),
          ]),
        ),
      );
    }
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(color: (meet ? _warn : n.good).withValues(alpha: .14), shape: BoxShape.circle),
              child: Icon(_roomIcon(voice, id), size: 36, color: meet ? _warn : n.good),
            ),
            const SizedBox(height: 14),
            Text(voice.nameOf(id), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 22), textAlign: TextAlign.center),
            if (meet) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: _warn.withValues(alpha: .1), borderRadius: BorderRadius.circular(10)),
                child: Row(children: [
                  Icon(host ? Icons.gavel : Icons.front_hand, size: 18, color: _warn),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(host ? 'Bạn là người chủ trì: vào là nói được ngay, cho phép hoặc mời xuống người phát biểu.' : 'Phòng họp có chủ trì: bạn vào ở chế độ nghe (mic tắt). Bấm "Giơ tay" để xin phát biểu.'),
                  ),
                ]),
              ),
            ],
            const SizedBox(height: 10),
            Text(roster.isEmpty ? 'Chưa có ai trong phòng. Vào trước để mọi người thấy.' : '${roster.length} người đang trong phòng', style: TextStyle(color: n.mut)),
            if (roster.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.center, children: [for (final r in roster.take(8)) Tooltip(message: store.userById(r['userId'] as int).name, child: Avatar(store, store.userById(r['userId'] as int), size: 44))]),
            ],
            const SizedBox(height: 20),
            Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: [
              FilledButton.icon(onPressed: () => voice.join(id), icon: const Icon(Icons.mic), label: Text(id is String && roster.isNotEmpty ? 'Tham gia' : 'Vào phòng')),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                onPressed: () => voice.join(id, withCam: true),
                icon: const Icon(Icons.videocam_outlined),
                label: const Text('Vào và bật camera'),
              ),
            ]),
            const SizedBox(height: 14),
            Text('Đổi micro, camera, loa ở nút Cài đặt khi đã vào phòng', style: TextStyle(color: n.faint, fontSize: 12)),
          ]),
        ),
      ),
    );
  }
}

/// [n] người -> (cột, hàng), giống web GRID.
(int, int) _grid(int n) => n <= 1 ? (1, 1) : n == 2 ? (2, 1) : n <= 4 ? (2, 2) : n <= 6 ? (3, 2) : n <= 9 ? (3, 3) : (4, (n / 4).ceil());

class _Room extends StatelessWidget {
  const _Room(this.store, this.voice, this.id);
  final Store store;
  final Voice voice;
  final Object id;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final roster = voice.rosterOf(id);
    final meet = voice.isMeeting(id);
    final items = meet ? roster.where((r) => r['speaker'] != false).toList() : roster;
    final audience = meet ? (roster.where((r) => r['speaker'] == false).toList()..sort((a, b) => _handKey(a).compareTo(_handKey(b)))) : <Map<String, dynamic>>[];
    final screens = items.where((r) => voice.screenOf(r['userId'] as int) != null).map((r) => r['userId'] as int).toList();
    Widget tile(Map<String, dynamic> r, {bool compact = false}) => _Tile(store, voice, r, meet: meet, compact: compact || items.length > 6);
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (screens.isNotEmpty) ...[
          Expanded(child: _Screens(store, voice, screens)),
          const SizedBox(height: 8),
          SizedBox(
            height: 112,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final r in items) Padding(padding: const EdgeInsets.only(right: 8), child: SizedBox(width: 180, child: tile(r, compact: true))),
            ]),
          ),
        ] else
          Expanded(
            child: items.isEmpty
                ? Center(child: Text('Chưa có người phát biểu. Chờ người chủ trì vào phòng.', style: TextStyle(color: n.mut)))
                : Builder(builder: (context) {
                    final (cols, rows) = _grid(items.length);
                    return Column(children: [
                      for (var y = 0; y < rows; y++)
                        Expanded(
                          child: Row(children: [
                            for (var x = 0; x < cols; x++)
                              Expanded(child: Padding(padding: const EdgeInsets.all(4), child: y * cols + x < items.length ? tile(items[y * cols + x]) : const SizedBox())),
                          ]),
                        ),
                    ]);
                  }),
          ),
        if (audience.isNotEmpty) _Audience(store, voice, audience),
      ]),
    );
  }

  static num _handKey(Map<String, dynamic> r) => ((r['hand'] ?? 0) as num) > 0 ? r['hand'] as num : 9e15;
}

void _fullscreen(BuildContext context, RTCVideoRenderer r, {bool mirror = false}) => Navigator.of(context).push(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (c) => Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onDoubleTap: () => Navigator.of(c).pop(),
        child: Stack(children: [
          Positioned.fill(child: RTCVideoView(r, mirror: mirror)),
          SafeArea(child: IconButton(onPressed: () => Navigator.of(c).pop(), icon: const Icon(Icons.close, color: Colors.white))),
        ]),
      ),
    ),
  ),
);

class _Tile extends StatelessWidget {
  const _Tile(this.store, this.voice, this.r, {required this.meet, this.compact = false});
  final Store store;
  final Voice voice;
  final Map<String, dynamic> r;
  final bool meet, compact;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final v = voice;
    final uid = r['userId'] as int;
    final mine = uid == v.myId;
    final u = store.userById(uid);
    final muted = mine ? v.muted || v.deafened || v.noMic : r['muted'] == true;
    final deaf = mine ? v.deafened : r['deafened'] == true;
    final link = v.linkOf(uid);
    final camR = v.renderer('cam$uid', v.camOf(uid));
    final talking = v.speaking.contains(uid);
    final hostTools = v.amHost && meet && !mine && r['host'] != true && !compact;
    return GestureDetector(
      onSecondaryTap: () => showVoiceUserMenu(context, store, v, uid),
      onLongPress: () => showVoiceUserMenu(context, store, v, uid),
      onDoubleTap: camR == null ? null : () => _fullscreen(context, camR, mirror: mine && v.mirrorSelf),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: n.card2,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: talking ? n.good : n.line, width: talking ? 3 : 1),
        ),
        child: Stack(fit: StackFit.expand, children: [
          if (camR != null)
            RTCVideoView(camR, mirror: mine && v.mirrorSelf, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)
          else
            Center(child: Avatar(store, u, size: compact ? 44 : 80)),
          Positioned(
            left: 8,
            top: 8,
            right: hostTools ? 120 : 8,
            child: Wrap(spacing: 4, runSpacing: 4, children: [
              if (r['host'] == true && meet) const _Chip('Chủ trì', _warn, icon: Icons.gavel),
              if (r['ai'] == true && !mine) Tooltip(message: 'Đang dùng lọc ồn AI', child: Icon(Icons.graphic_eq, size: 16, color: n.mut)),
              if (r['screen'] == true) const _Chip('TRỰC TIẾP', _live),
              if (link != 'connected') _Chip(link == 'lost' ? 'Không nối được' : 'Đang kết nối…', _warn),
              if (!mine && v.flag('umute', uid)) _Chip('Đã tắt tiếng', n.faint, icon: Icons.volume_off),
            ]),
          ),
          if (hostTools)
            Positioned(
              right: 6,
              top: 6,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                _MiniBtn(Icons.mic_off, 'Tắt mic người này', () => v.mod('mute', uid)),
                const SizedBox(width: 4),
                _MiniBtn(Icons.front_hand, 'Mời về chế độ nghe', () => v.mod('revoke', uid), label: 'Mời xuống'),
              ]),
            ),
          Positioned(
            left: 8,
            bottom: 8,
            right: 8,
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: .55), borderRadius: BorderRadius.circular(8)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(child: Text('${u.name}${mine ? ' (bạn)' : ''}', overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600))),
                  if (muted) ...[const SizedBox(width: 4), Icon(Icons.mic_off, size: 14, color: n.bad)],
                  if (deaf) ...[const SizedBox(width: 4), Icon(Icons.headset_off, size: 14, color: n.bad)],
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _MiniBtn extends StatelessWidget {
  const _MiniBtn(this.icon, this.tip, this.onTap, {this.label, this.color});
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  final String? label;
  final Color? color;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: tip,
    child: Material(
      color: (color ?? Colors.black).withValues(alpha: color == null ? .55 : .9),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 14, color: Colors.white),
            if (label != null) ...[const SizedBox(width: 4), Text(label!, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700))],
          ]),
        ),
      ),
    ),
  );
}

/// Màn hình đang chia sẻ: một màn lớn, các màn khác thu nhỏ bên dưới (bấm để đổi).
class _Screens extends StatelessWidget {
  const _Screens(this.store, this.voice, this.uids);
  final Store store;
  final Voice voice;
  final List<int> uids;
  @override
  Widget build(BuildContext context) {
    final foc = uids.contains(voice.focus) ? voice.focus! : uids.first;
    final others = uids.where((u) => u != foc).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(child: _ScreenView(store, voice, foc)),
      if (others.isNotEmpty) ...[
        const SizedBox(height: 6),
        SizedBox(
          height: 84,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final uid in others)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Tooltip(
                  message: 'Xem lớn màn hình của ${uid == voice.myId ? 'bạn' : store.userById(uid).name}',
                  child: InkWell(
                    onTap: () => voice.setFocus(uid),
                    child: Container(
                      width: 150,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(10)),
                      child: Stack(fit: StackFit.expand, children: [
                        if (voice.renderer('scr$uid', voice.screenOf(uid)) case final r?) RTCVideoView(r),
                        Positioned(
                          left: 4,
                          bottom: 4,
                          right: 4,
                          child: Row(children: [
                            const _Chip('TRỰC TIẾP', _live),
                            const SizedBox(width: 4),
                            Expanded(child: Text(uid == voice.myId ? 'Bạn' : store.userById(uid).name, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 11))),
                          ]),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      ],
    ]);
  }
}

class _ScreenView extends StatelessWidget {
  const _ScreenView(this.store, this.voice, this.uid);
  final Store store;
  final Voice voice;
  final int uid;
  @override
  Widget build(BuildContext context) {
    final v = voice;
    final mine = uid == v.myId;
    final r = v.renderer('scr$uid', v.screenOf(uid));
    final hasAudio = v.hasScreenAudio(uid);
    final stat = v.sstat[uid];
    final name = store.userById(uid).name;
    return GestureDetector(
      onDoubleTap: r == null ? null : () => _fullscreen(context, r),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(14)),
        child: Stack(fit: StackFit.expand, children: [
          if (r != null) RTCVideoView(r) else const Center(child: CircularProgressIndicator()),
          Positioned(
            left: 10,
            top: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: .6), borderRadius: BorderRadius.circular(6)),
              child: Text(stat ?? 'Đang đo chất lượng…', style: TextStyle(color: v.sstatWarn.contains(uid) ? _warn : Colors.white70, fontSize: 11)),
            ),
          ),
          if (mine && v.shareQ != null)
            Positioned(right: 10, top: 10, child: _MiniBtn(Icons.settings, 'Đổi chất lượng hoặc dừng chia sẻ', () => openShareMenu(context, store, v), label: v.shareQ!.sub)),
          Positioned(
            left: 10,
            bottom: 10,
            right: mine ? 10 : 250,
            child: Row(children: [
              const _Chip('TRỰC TIẾP', _live),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  mine ? 'Bạn đang chia sẻ màn hình${hasAudio ? ' · có âm thanh máy' : ' · không có âm thanh'}' : '$name đang chia sẻ màn hình',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, shadows: [Shadow(blurRadius: 4)]),
                ),
              ),
            ]),
          ),
          if (!mine) Positioned(right: 10, bottom: 8, child: _ScreenVolume(v, uid, hasAudio)),
        ]),
      ),
    );
  }
}

/// Âm lượng màn hình đang xem (chỉ khi người chia sẻ gửi kèm âm thanh máy).
class _ScreenVolume extends StatelessWidget {
  const _ScreenVolume(this.v, this.uid, this.hasAudio);
  final Voice v;
  final int uid;
  final bool hasAudio;
  @override
  Widget build(BuildContext context) {
    final box = BoxDecoration(color: Colors.black.withValues(alpha: .6), borderRadius: BorderRadius.circular(10));
    if (!hasAudio) {
      return Tooltip(
        message: 'Người chia sẻ không gửi kèm âm thanh máy',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: box,
          child: const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.volume_off, size: 16, color: Colors.white70), SizedBox(width: 6), Text('Không có âm thanh', style: TextStyle(color: Colors.white70, fontSize: 12))]),
        ),
      );
    }
    final muted = v.flag('smute', uid);
    final val = muted ? 0 : v.vol('svol', uid);
    return Container(
      width: 230,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: box,
      child: Row(children: [
        IconButton(
          tooltip: muted ? 'Bật tiếng màn hình' : 'Tắt tiếng màn hình',
          visualDensity: VisualDensity.compact,
          onPressed: () => v.setPref('smute', uid, !muted),
          icon: Icon(muted || val == 0 ? Icons.volume_off : Icons.volume_up, color: Colors.white, size: 18),
        ),
        Expanded(child: Slider(value: val.toDouble(), max: 200, divisions: 40, onChanged: (x) => v.setVol('svol', uid, x.round()))),
        SizedBox(width: 38, child: Text('$val%', style: const TextStyle(color: Colors.white, fontSize: 11))),
      ]),
    );
  }
}

/// Phòng họp: người nghe, ai giơ tay trước đứng trước; chủ trì có nút cho / không cho phát biểu.
class _Audience extends StatelessWidget {
  const _Audience(this.store, this.voice, this.list);
  final Store store;
  final Voice voice;
  final List<Map<String, dynamic>> list;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final hands = list.where((r) => ((r['hand'] ?? 0) as num) > 0).length;
    final host = voice.amHost;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(color: n.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: n.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.groups_outlined, size: 16, color: n.mut),
          const SizedBox(width: 6),
          Text('Người nghe · ${list.length}', style: TextStyle(color: n.mut, fontWeight: FontWeight.w700, fontSize: 12)),
          if (hands > 0) ...[const SizedBox(width: 8), _Chip('$hands người giơ tay', _warn, icon: Icons.front_hand)],
        ]),
        const SizedBox(height: 6),
        SizedBox(
          height: host ? 96 : 70,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final (i, r) in list.indexed)
              Builder(builder: (context) {
                final uid = r['userId'] as int;
                final up = ((r['hand'] ?? 0) as num) > 0;
                return GestureDetector(
                  onSecondaryTap: () => showVoiceUserMenu(context, store, voice, uid),
                  onLongPress: () => showVoiceUserMenu(context, store, voice, uid),
                  child: SizedBox(
                    width: 84,
                    child: Column(children: [
                      Badge(
                        isLabelVisible: up,
                        backgroundColor: _warn,
                        label: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.front_hand, size: 10, color: Colors.white), Text('${i + 1}')]),
                        child: Avatar(store, store.userById(uid), size: 40),
                      ),
                      const SizedBox(height: 4),
                      Text('${store.userById(uid).name}${uid == voice.myId ? ' (bạn)' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
                      if (host)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            if (up) ...[
                              _MiniBtn(Icons.check, 'Cho phát biểu', () => voice.mod('allow', uid), color: n.good),
                              const SizedBox(width: 4),
                              _MiniBtn(Icons.close, 'Từ chối', () => voice.mod('deny', uid), color: n.bad),
                            ] else
                              _MiniBtn(Icons.mic, 'Mời phát biểu', () => voice.mod('allow', uid), color: n.acc),
                          ]),
                        ),
                    ]),
                  ),
                );
              }),
          ]),
        ),
      ]),
    );
  }
}

/// Thanh điều khiển dưới phòng: mic / giơ tay, camera, chia sẻ ▾, điều hành ▾, tắt loa, cài đặt, rời phòng.
class _Dock extends StatelessWidget {
  const _Dock(this.store, this.voice, this.id);
  final Store store;
  final Voice voice;
  final Object id;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final v = voice;
    final muted = v.muted || v.deafened || v.noMic;
    final meet = v.isMeeting(id);
    final cfg = meet ? v.cfgOf(id) : const <String, dynamic>{};
    final myHand = ((v.member(v.myId)?['hand'] ?? 0) as num) > 0;
    final canShare = v.amSpeaker && (cfg['hostShare'] != true || v.amHost);
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
      decoration: BoxDecoration(color: n.card, border: Border(top: BorderSide(color: n.line))),
      child: SafeArea(
        top: false,
        child: Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: [
          if (v.amSpeaker)
            _DockBtn(muted ? Icons.mic_off : Icons.mic, muted ? 'Bật mic' : 'Tắt mic', v.toggleMute, off: muted)
          else if (cfg['noHands'] == true && !myHand)
            _DockBtn(Icons.front_hand, 'Đã tắt giơ tay', () => v.toast('Người chủ trì đang tắt giơ tay'), off: true)
          else
            _DockBtn(Icons.front_hand, myHand ? 'Hạ tay' : 'Giơ tay', v.raiseHand, on: myHand),
          _DockBtn(v.cam != null ? Icons.videocam : Icons.videocam_off, v.cam != null ? 'Tắt camera' : 'Bật camera', v.toggleCam, on: v.cam != null),
          if (canShare) _DockBtn(Icons.screen_share, v.screen != null ? '${v.shareQ?.name ?? ''} ▾' : 'Chia sẻ ▾', () => openShareMenu(context, store, v), on: v.screen != null),
          if (meet && v.amHost) _DockBtn(Icons.gavel, 'Điều hành ▾', () => _hostMenu(context, v)),
          _DockBtn(v.deafened ? Icons.headset_off : Icons.headset, v.deafened ? 'Bật loa' : 'Tắt loa', v.toggleDeafen, off: v.deafened),
          _DockBtn(Icons.settings_outlined, 'Cài đặt', () => showDialog(context: context, builder: (_) => _VoiceSettings(v))),
          _DockBtn(Icons.call_end, 'Rời phòng', () => v.leave(), leave: true),
        ]),
      ),
    );
  }
}

class _DockBtn extends StatelessWidget {
  const _DockBtn(this.icon, this.label, this.onTap, {this.on = false, this.off = false, this.leave = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool on, off, leave;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final bg = leave ? n.bad : off ? n.bad.withValues(alpha: .16) : on ? n.acc.withValues(alpha: .18) : n.card2;
    final fg = leave ? Colors.white : off ? n.bad : on ? n.acct : n.tx;
    return Tooltip(
      message: label,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(
            width: 82,
            height: 56,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, color: fg, size: 22),
              const SizedBox(height: 2),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Chia sẻ màn hình: chọn chất lượng (giới hạn theo gói), rồi chọn màn hình / cửa sổ (máy tính).
Future<void> openShareMenu(BuildContext context, Store store, Voice v) async {
  final no = v.shareBlocked();
  if (no != null) return v.toast(no);
  final q = await showDialog<ShareQ>(context: context, builder: (_) => _ShareDialog(store, v));
  if (q == null || !context.mounted) return;
  if (v.screen != null) return v.changeScreenQuality(q);
  DesktopCapturerSource? src;
  if (v.desktopPicker) {
    src = await showDialog<DesktopCapturerSource>(context: context, builder: (_) => _SourcePicker(v));
    if (src == null) return;
  }
  await v.startScreen(q, source: src);
}

class _ShareDialog extends StatefulWidget {
  const _ShareDialog(this.store, this.v);
  final Store store;
  final Voice v;
  @override
  State<_ShareDialog> createState() => _ShareDialogState();
}

class _ShareDialogState extends State<_ShareDialog> {
  late ShareQ q = widget.v.shareQ ?? widget.v.shareCfg();
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final v = widget.v;
    final (lh, lf) = v.shareLimit;
    final viewers = (v.rosterOf(v.chId).length - 1).clamp(1, 99);
    Widget seg<T>(String label, List<(T, String, String, String?)> opts, T cur, void Function(T) pick) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(color: n.mut, fontSize: 12, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final (val, title, sub, locked) in opts)
            Tooltip(
              message: locked == null ? '' : 'Cần gói $locked',
              child: ChoiceChip(
                avatar: locked == null ? null : const Icon(Icons.lock_outline, size: 14),
                label: Text(sub.isEmpty ? title : '$title · $sub'),
                selected: val == cur,
                onSelected: locked == null ? (_) => pick(val) : null,
              ),
            ),
        ]),
      ]),
    );
    return AlertDialog(
      title: Text(v.screen != null ? 'Đổi chất lượng chia sẻ' : 'Chia sẻ màn hình'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            seg<int>('Độ phân giải', [for (final e in ShareQ.sizes.entries) (e.key, e.value.$3, e.key == 1440 ? '1440p' : '', e.key > lh ? Voice.planFor(e.key, 30) : null)], q.res, (x) => setState(() => q = ShareQ(x, q.fps, q.hint))),
            seg<int>('Khung hình', [for (final f in ShareQ.rates) (f, '$f', 'hình/giây', f > lf ? Voice.planFor(720, f) : null)], q.fps, (x) => setState(() => q = ShareQ(q.res, x, q.hint))),
            seg<String>('Ưu tiên', [('text', 'Nét chữ', 'tài liệu, code', null), ('motion', 'Mượt', 'video, game', null)], q.hint, (x) => setState(() => q = ShareQ(q.res, q.fps, x))),
            if (v.screen == null && v.desktopPicker)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: v.shareAudio,
                onChanged: (x) => setState(() => v.shareAudio = x),
                title: const Text('Kèm âm thanh máy'),
                subtitle: const Text('Gửi cả tiếng đang phát trên máy. Nếu người khác nghe vọng lại giọng mình thì tắt mục này.'),
              ),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: (q.heavy ? _warn : n.acc).withValues(alpha: .1), borderRadius: BorderRadius.circular(10)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(q.sub, style: const TextStyle(fontWeight: FontWeight.w700)),
                Text('≈ ${q.mbps} Mbps mỗi người xem${viewers > 1 ? ' · $viewers người ≈ ${(q.mbps * viewers).toStringAsFixed(1)} Mbps tải lên' : ''}', style: TextStyle(color: n.mut, fontSize: 12)),
              ]),
            ),
            const SizedBox(height: 8),
            Text('Gói ${widget.store.company['planName'] ?? ''}: tối đa ${ShareQ.sizes[lh]?.$3 ?? '${lh}p'} $lf hình/giây', style: TextStyle(color: n.faint, fontSize: 12)),
          ]),
        ),
      ),
      actions: [
        if (v.screen != null)
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              v.stopScreen();
            },
            child: Text('Dừng chia sẻ', style: TextStyle(color: n.bad)),
          ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
        FilledButton.icon(onPressed: () => Navigator.pop(context, q), icon: Icon(v.screen != null ? Icons.check : Icons.screen_share), label: Text(v.screen != null ? 'Áp dụng' : 'Bắt đầu chia sẻ')),
      ],
    );
  }
}

/// Chọn màn hình hoặc cửa sổ để chia sẻ (máy tính).
class _SourcePicker extends StatelessWidget {
  const _SourcePicker(this.v);
  final Voice v;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return AlertDialog(
      title: const Text('Chọn nội dung để chia sẻ'),
      content: SizedBox(
        width: 640,
        height: 420,
        child: FutureBuilder<List<DesktopCapturerSource>>(
          future: v.screenSources(),
          builder: (context, snap) {
            if (snap.hasError) return Center(child: Text('Không lấy được danh sách màn hình: ${snap.error}', style: TextStyle(color: n.bad)));
            final list = snap.data;
            if (list == null) return const Center(child: CircularProgressIndicator());
            if (list.isEmpty) return Center(child: Text('Không thấy màn hình hay cửa sổ nào', style: TextStyle(color: n.mut)));
            return ListView(children: [
              for (final (type, title) in [(SourceType.Screen, 'Toàn màn hình'), (SourceType.Window, 'Cửa sổ')])
                if (list.any((s) => s.type == type)) ...[
                  Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(title, style: TextStyle(color: n.mut, fontWeight: FontWeight.w700, fontSize: 12))),
                  Wrap(spacing: 10, runSpacing: 10, children: [
                    for (final s in list.where((s) => s.type == type))
                      InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () => Navigator.pop(context, s),
                        child: Container(
                          width: 190,
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(10), border: Border.all(color: n.line)),
                          child: Column(children: [
                            AspectRatio(
                              aspectRatio: 16 / 9,
                              child: s.thumbnail != null && s.thumbnail!.isNotEmpty ? Image.memory(s.thumbnail!, fit: BoxFit.contain, gaplessPlayback: true) : Icon(type == SourceType.Screen ? Icons.desktop_windows_outlined : Icons.web_asset, size: 40, color: n.faint),
                            ),
                            const SizedBox(height: 4),
                            Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                          ]),
                        ),
                      ),
                  ]),
                ],
            ]);
          },
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ'))],
    );
  }
}

/// Bảng điều hành phòng họp của người chủ trì (giữ tới khi phòng trống).
void _hostMenu(BuildContext context, Voice v) => showDialog(
  context: context,
  builder: (c) => ListenableBuilder(
    listenable: v,
    builder: (c, _) {
      if (!v.amHost) return const SizedBox.shrink();
      final cfg = v.cfgOf(v.chId);
      final roster = v.rosterOf(v.chId);
      final listen = roster.where((r) => r['speaker'] == false).length;
      final hands = roster.where((r) => ((r['hand'] ?? 0) as num) > 0).length;
      Widget tg(String k, bool on, String title, String sub, bool Function(bool) map) => SwitchListTile(contentPadding: EdgeInsets.zero, value: on, onChanged: (x) => v.setCfg(k, map(x)), title: Text(title), subtitle: Text(sub, style: const TextStyle(fontSize: 12)));
      void act(String a, String msg) {
        v.mod(a);
        v.toast(msg);
      }

      return AlertDialog(
        title: const Row(children: [Icon(Icons.gavel, size: 20), SizedBox(width: 8), Text('Điều hành phòng họp')]),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Quyền trong phòng', style: TextStyle(color: c.neo.mut, fontWeight: FontWeight.w700, fontSize: 12)),
              tg('lock', cfg['lock'] == true, 'Khoá phòng', 'Người mới không vào được; người đang ở trong phòng vẫn ở lại', (x) => x),
              tg('open', cfg['open'] == true, 'Ai vào cũng được nói', 'Bỏ chế độ nghe cho người vào sau; người đang nghe bấm "Cho tất cả phát biểu"', (x) => x),
              tg('noHands', cfg['noHands'] != true, 'Cho giơ tay', 'Tắt đi thì người nghe không xin phát biểu được, tay đang giơ được hạ hết', (x) => !x),
              tg('hostShare', cfg['hostShare'] == true, 'Chỉ chủ trì chia sẻ màn hình', 'Màn hình người khác đang chia sẻ sẽ dừng', (x) => x),
              const SizedBox(height: 8),
              Text('Thao tác nhanh', style: TextStyle(color: c.neo.mut, fontWeight: FontWeight.w700, fontSize: 12)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                OutlinedButton.icon(onPressed: () => act('muteall', 'Đã tắt mic mọi người'), icon: const Icon(Icons.mic_off, size: 16), label: const Text('Tắt mic tất cả')),
                OutlinedButton.icon(onPressed: listen == 0 ? null : () => act('allowall', 'Đã cho tất cả phát biểu'), icon: const Icon(Icons.mic, size: 16), label: Text('Cho tất cả phát biểu${listen > 0 ? ' ($listen)' : ''}')),
                OutlinedButton.icon(onPressed: hands == 0 ? null : () => act('lowerall', 'Đã hạ tất cả tay'), icon: const Icon(Icons.front_hand, size: 16), label: Text('Hạ tất cả tay${hands > 0 ? ' ($hands)' : ''}')),
              ]),
              const SizedBox(height: 10),
              Text('Nhấn giữ (hoặc chuột phải) vào một người để tắt mic, mời xuống hoặc mời ra khỏi phòng. Cài đặt này giữ tới khi phòng trống.', style: TextStyle(color: c.neo.faint, fontSize: 12)),
            ]),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Đóng'))],
      );
    },
  ),
);

/// Menu một người (chuột phải / nhấn giữ): hồ sơ, nhắn tin, âm lượng và tắt tiếng riêng trên máy này, quyền chủ trì.
Future<void> showVoiceUserMenu(BuildContext context, Store store, Voice v, int uid) => showDialog(
  context: context,
  builder: (c) => ListenableBuilder(
    listenable: v,
    builder: (c, _) {
      final n = c.neo;
      final u = store.userById(uid);
      final me = uid == v.myId;
      final r = v.chId != null ? v.member(uid) : null;
      final inRoom = r != null && !me;
      final host = v.amHost && !me && r != null && r['host'] != true && v.isMeeting(v.chId);
      Widget slider(String k, String label) {
        final val = v.vol(k, uid);
        return Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(color: n.mut, fontSize: 12, fontWeight: FontWeight.w700)),
            Row(children: [
              Expanded(child: Slider(value: val.toDouble(), max: 200, divisions: 40, label: '$val%', onChanged: (x) => v.setVol(k, uid, x.round()))),
              SizedBox(width: 44, child: Text('$val%')),
            ]),
          ]),
        );
      }

      Widget chk(String k, String label) => CheckboxListTile(contentPadding: EdgeInsets.zero, dense: true, value: v.flag(k, uid), onChanged: (x) => v.setPref(k, uid, x == true), title: Text(label));
      Widget item(IconData ic, String label, VoidCallback f, {bool danger = false}) => ListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        leading: Icon(ic, size: 20, color: danger ? n.bad : null),
        title: Text(label, style: TextStyle(color: danger ? n.bad : null)),
        onTap: () {
          Navigator.pop(c);
          f();
        },
      );
      return AlertDialog(
        title: Row(children: [
          Avatar(store, u, size: 32),
          const SizedBox(width: 10),
          Expanded(child: Text('${u.name}${me ? ' (bạn)' : ''}', overflow: TextOverflow.ellipsis)),
        ]),
        content: SizedBox(
          width: 360,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              item(Icons.person_outline, 'Xem hồ sơ', () => showProfile(context, store, uid)),
              if (!me && !u.bot)
                item(Icons.chat_bubble_outline, 'Nhắn tin', () async {
                  await store.openDmWith(uid);
                  store.go('chat');
                  if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
                }),
              if (inRoom) ...[
                const Divider(),
                slider('uvol', 'Âm lượng giọng nói'),
                chk('umute', 'Tắt tiếng trên máy tôi'),
                if (r['screen'] == true) ...[slider('svol', 'Âm lượng màn hình chia sẻ'), chk('smute', 'Tắt tiếng màn hình')],
              ],
              if (host) ...[
                const Divider(),
                Text('Chủ trì', style: TextStyle(color: n.mut, fontSize: 12, fontWeight: FontWeight.w700)),
                item(Icons.mic_off, 'Tắt mic người này', () => v.mod('mute', uid)),
                r['speaker'] == false ? item(Icons.mic, 'Cho phát biểu', () => v.mod('allow', uid)) : item(Icons.front_hand, 'Mời về chế độ nghe', () => v.mod('revoke', uid)),
                item(Icons.logout, 'Mời ra khỏi phòng', () => v.mod('kick', uid), danger: true),
              ],
              if (inRoom) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Âm lượng và tắt tiếng chỉ áp dụng trên máy của bạn.', style: TextStyle(color: n.faint, fontSize: 12))),
            ]),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Đóng'))],
      );
    },
  ),
);

/// Cài đặt giọng nói và video: chọn micro, camera, loa.
class _VoiceSettings extends StatelessWidget {
  const _VoiceSettings(this.v);
  final Voice v;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return AlertDialog(
      title: const Text('Giọng nói và video'),
      content: SizedBox(
        width: 420,
        child: FutureBuilder<List<MediaDeviceInfo>>(
          future: v.devices(),
          builder: (context, snap) {
            final list = snap.data;
            if (list == null) return const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()));
            Widget pick(String kind, String key, String label, Future<void> Function(String?) set) {
              final opts = list.where((d) => d.kind == kind).toList();
              final cur = v.pref(key);
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: DropdownButtonFormField<String?>(
                  initialValue: opts.any((d) => d.deviceId == cur) ? cur : null,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: label),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('Mặc định của máy')),
                    for (final d in opts) DropdownMenuItem(value: d.deviceId, child: Text(d.label.isEmpty ? d.deviceId : d.label, overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: opts.isEmpty ? null : (x) => set(x),
                ),
              );
            }

            return SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                pick('audioinput', 'mic', 'Micro', v.setMic),
                pick('videoinput', 'cam', 'Camera', v.setCam),
                pick('audiooutput', 'spk', 'Loa / tai nghe', v.setSpeaker),
                Text(
                  'App dùng bộ lọc sẵn có của WebRTC (khử vọng, lọc ồn, tự cân âm lượng). Lọc ồn AI (RNNoise) hiện chỉ có trên bản web. Âm thanh và hình đi thẳng giữa các máy, tối đa ${v.maxPeople} người một phòng.',
                  style: TextStyle(color: n.faint, fontSize: 12),
                ),
              ]),
            );
          },
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Đóng'))],
    );
  }
}
