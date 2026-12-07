import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart' show DesktopCapturerSource, MediaDeviceInfo, RTCVideoRenderer, RTCVideoView, RTCVideoViewObjectFit, SourceType;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../store.dart';
import '../theme.dart';
import '../voice.dart';
import 'common.dart';
import 'icons.dart';
import 'profile.dart';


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
    if (!mounted) return;
    final n = context.neo;
    // .toast của web: viên giữa đáy, rộng theo chữ, nền --tx chữ --bg
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      backgroundColor: Colors.transparent,
      elevation: 0,
      padding: EdgeInsets.zero,
      duration: Duration(milliseconds: ms),
      content: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          decoration: BoxDecoration(color: n.tx, borderRadius: BorderRadius.circular(12), boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 24, offset: Offset(0, 8))]),
          child: Text(m, style: TextStyle(color: n.bg, fontSize: 14, fontWeight: FontWeight.w600)),
        ),
      ),
    ));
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

/// Nút "Gọi thoại" / "Gọi video" ở đầu cuộc trò chuyện riêng (web: renderDm, .btn.ibtn.call màu xanh).
class CallButtons extends StatelessWidget {
  const CallButtons(this.store, this.voice, this.threadId, {super.key});
  final Store store;
  final Voice voice;
  final int threadId;
  @override
  Widget build(BuildContext context) {
    final t = store.dmOf('d:$threadId');
    if (t == null || !t.canSend) return const SizedBox.shrink();
    final n = context.neo;
    return Row(mainAxisSize: MainAxisSize.min, spacing: MediaQuery.sizeOf(context).width <= 760 ? 6 : 12, children: [
      IconBox('phone', tip: 'Gọi thoại', boxed: true, size: 40, color: n.good, onTap: () => callFromUi(context, store, voice, threadId)),
      IconBox('video', tip: 'Gọi video', boxed: true, size: 40, color: n.good, onTap: () => callFromUi(context, store, voice, threadId, video: true)),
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
        final side = MediaQuery.sizeOf(context).width <= 760 ? 10.0 : 24.0;
        return Container(
          margin: EdgeInsets.fromLTRB(side, 10, side, 0),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(color: Color.alphaBlend(n.good.withValues(alpha: .14), n.card2), borderRadius: BorderRadius.circular(12)),
          child: Row(spacing: 10, children: [
            NeoIcon('phone', size: 16, color: n.good),
            Expanded(child: Text(inCall ? 'Bạn đang trong cuộc gọi' : '${voice.nameOf(room)} đang chờ trong cuộc gọi', style: TextStyle(color: n.good, fontWeight: FontWeight.w700, fontSize: 14))),
            WebBtn(
              inCall ? 'Mở cuộc gọi' : 'Tham gia',
              small: true,
              primary: true,
              onTap: () => inCall ? openVoiceStage(context, store, voice, room) : callFromUi(context, store, voice, threadId, joinOnly: true),
            ),
          ]),
        );
      },
    );
  }
}

/// Hộp cuộc gọi đến (callbox của web): ảnh có vòng sáng, tên, Từ chối / Nghe / Nghe bằng video.
class IncomingCallBox extends StatelessWidget {
  const IncomingCallBox(this.voice, {super.key, required this.onAnswer});
  final Voice voice;
  final void Function(String how) onAnswer;
  @override
  Widget build(BuildContext context) {
    final m = voice.incoming;
    if (m == null) return const SizedBox.shrink();
    final n = context.neo;
    final narrow = MediaQuery.sizeOf(context).width <= 760;
    final video = m['video'] == true;
    final t = voice.store.dmOf('d:${m['threadId']}');
    final u = t != null ? User(t.other) : voice.store.userById(m['from'] as int);
    Widget btn(String how, String ic, Color c, String label) => Semantics(
      button: true,
      label: label,
      child: Tooltip(
        message: label,
        child: Hover(
          builder: (h) => GestureDetector(
            onTap: () => onAnswer(how),
            child: AnimatedScale(
              scale: h ? 1.08 : 1,
              duration: const Duration(milliseconds: 120),
              child: Container(width: 56, height: 56, decoration: BoxDecoration(color: c, shape: BoxShape.circle), alignment: Alignment.center, child: NeoIcon(ic, size: 24, color: Colors.white)),
            ),
          ),
        ),
      ),
    );
    return Positioned(
      right: narrow ? 12 : 24,
      left: narrow ? 12 : null,
      bottom: narrow ? 76 : 24,
      width: narrow ? null : 300,
      child: Material(
        color: n.card,
        elevation: 24,
        shadowColor: Colors.black,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: n.line)),
        child: Semantics(
          label: 'Cuộc gọi đến',
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Stack(clipBehavior: Clip.none, children: [
                Avatar(voice.store, u, size: 76),
                Positioned(left: -6, top: -6, right: -6, bottom: -6, child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: n.good, width: 3))))),
              ]),
              const SizedBox(height: 14),
              Text(u.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700), textAlign: TextAlign.center),
              const SizedBox(height: 4),
              Text('đang gọi ${video ? 'video' : 'thoại'} cho bạn…', style: TextStyle(color: n.mut, fontSize: 13)),
              const SizedBox(height: 20),
              Row(mainAxisAlignment: MainAxisAlignment.center, spacing: 18, children: [
                btn('no', 'hangup', n.bad, 'Từ chối'),
                btn('audio', 'phone', n.good, 'Nghe'),
                if (video) btn('video', 'video', n.good, 'Nghe bằng video'),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

String _roomIc(Voice v, Object? id) => v.isMeeting(id) ? 'podium' : 'speaker';

/// Một phòng thoại trong danh sách kênh (`.ch.vch` của web): loa / bục họp 17, tên, "n/tối đa"; đang ở trong phòng thì chữ xanh.
class VoiceChannelTile extends StatefulWidget {
  const VoiceChannelTile(this.store, this.voice, this.ch, {super.key, required this.onOpen});
  final Store store;
  final Voice voice;
  final Channel ch;
  final VoidCallback onOpen;
  @override
  State<VoiceChannelTile> createState() => _VoiceChannelTileState();
}

class _VoiceChannelTileState extends State<VoiceChannelTile> {
  bool _h = false;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final voice = widget.voice, ch = widget.ch;
    final count = voice.rosterOf(ch.id).length;
    final joined = voice.chId == ch.id;
    final on = voice.viewing == ch.id && MediaQuery.sizeOf(context).width > 760 && widget.store.section == 'voice';
    final fg = joined ? n.good : on || _h ? n.tx : n.faint;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Tooltip(
        message: '${voice.isMeeting(ch.id) ? 'Phòng họp có chủ trì' : 'Phòng thoại'}${joined ? '' : ' · bấm để vào'}',
        waitDuration: const Duration(milliseconds: 600),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _h = true),
          onExit: (_) => setState(() => _h = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onOpen,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
              decoration: BoxDecoration(color: on || _h ? n.card2 : null, borderRadius: BorderRadius.circular(8)),
              child: Row(children: [
                NeoIcon(voice.isMeeting(ch.id) ? 'podium' : 'speaker', size: 17, color: fg),
                const SizedBox(width: 8),
                Expanded(child: Text(ch.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, height: 1.3, color: fg, fontWeight: joined || on ? FontWeight.w600 : FontWeight.w500))),
                if (voice.recOf(ch.id) != null) RecBadge(voice.recOf(ch.id)!, small: true),
                if (count > 0) Text('$count/${voice.maxPeople}', style: TextStyle(color: n.faint, fontSize: 11, fontWeight: FontWeight.w600)),
              ]),
            ),
          ),
        ),
      ),
      VoiceRoster(widget.store, voice, ch.id),
    ]);
  }
}

/// Người đang ở trong một phòng thoại, ngay dưới tên phòng (`.vlist` / `vuRow` của web): ảnh 22, tên 13, biểu tượng chức vụ và trạng thái.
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
      padding: const EdgeInsets.only(left: 30, top: 2, bottom: 6),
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
            Widget st(String ic, Color c, String t) => Tooltip(message: t, child: NeoIcon(ic, size: 13, color: c));
            return GestureDetector(
              onSecondaryTap: () => showVoiceUserMenu(context, store, voice, uid),
              onLongPress: () => showVoiceUserMenu(context, store, voice, uid),
              child: Tooltip(
                message: tip,
                waitDuration: const Duration(milliseconds: 600),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 2),
                  padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 6),
                  child: Row(children: [
                    Container(
                      decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: talking ? [BoxShadow(color: n.side, spreadRadius: 2), BoxShadow(color: n.good, spreadRadius: 4)] : null),
                      child: Avatar(store, u, size: 22),
                    ),
                    const SizedBox(width: 6),
                    Expanded(child: Text(u.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: talking ? n.tx : listener ? n.faint : n.mut))),
                    const SizedBox(width: 6),
                    Row(mainAxisSize: MainAxisSize.min, spacing: 3, children: [
                      if (roleStyles[u.position] != null) RoleIcon(u.position, size: 13),
                      if (v['host'] == true) st('gavel', const Color(0xFFB88CFF), 'Chủ trì'),
                      if (((v['hand'] ?? 0) as num) > 0) st('hand', const Color(0xFFFFC83D), 'Đang giơ tay'),
                      if (v['screen'] == true) const _LiveDot(),
                      if (deaf) st('headOff', n.bad, 'Đã tắt âm thanh') else if (muted) st('micOff', n.bad, 'Đã tắt micro'),
                    ]),
                  ]),
                ),
              ),
            );
          }),
      ]),
    );
  }
}

/// `.live.live-ic`: ô đỏ bo 5 có biểu tượng màn hình trắng 11.
class _LiveDot extends StatelessWidget {
  const _LiveDot();
  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Đang chia sẻ màn hình',
    child: Container(
      padding: const EdgeInsets.fromLTRB(4, 3, 4, 3),
      decoration: BoxDecoration(color: context.neo.bad, borderRadius: BorderRadius.circular(5)),
      child: const NeoIcon('screen', size: 11, color: Colors.white),
    ),
  );
}

/// Khung trạng thái phòng thoại trên thẻ cá nhân (`.me-dock .vpanel` của web): vạch sóng + "Đã kết nối thoại" (xanh) /
/// "Đang kết nối…" (vàng), "tên phòng / phạm vi"; nút camera, chia sẻ màn hình, lọc ồn AI, rời phòng.
class VoicePanel extends StatefulWidget {
  const VoicePanel(this.store, this.voice, {super.key, required this.onOpen});
  final Store store;
  final Voice voice;
  final VoidCallback onOpen; // mở màn hình phòng đang ở
  @override
  State<VoicePanel> createState() => _VoicePanelState();
}

class _VoicePanelState extends State<VoicePanel> {
  bool? _ai;

  Future<void> _toggleAi() async {
    final p = await SharedPreferences.getInstance();
    final v = !(p.getBool('voice.ai') ?? true);
    await p.setBool('voice.ai', v);
    if (mounted) setState(() => _ai = v);
    final vo = widget.voice;
    if (vo.chId != null) await vo.setMic(vo.pref('mic')); // mở lại micro với lọc ồn mới, như Cài đặt
  }

  String _scope(Object? id) {
    final c = widget.voice.channel(id);
    final t = c?.teamId == null ? null : ((widget.store.boot['teams'] ?? []) as List).where((t) => t['id'] == c!.teamId).firstOrNull;
    return t != null ? 'Nhóm ${t['name']}' : widget.voice.scopeOf(id);
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.voice;
    if (v.chId == null) return const SizedBox.shrink();
    if (_ai == null) SharedPreferences.getInstance().then((p) => mounted ? setState(() => _ai = p.getBool('voice.ai') ?? true) : null);
    final n = context.neo;
    final failed = v.failed;
    final pending = v.pending;
    final warn = pending || failed > 0;
    final color = warn ? n.warn : n.good;
    final label = pending ? 'Đang kết nối…' : failed > 0 ? 'Chưa nối được $failed người' : 'Đã kết nối thoại';
    final dm = v.chId is String;
    Widget ib(String ic, String tip, VoidCallback f, {bool on = false, bool danger = false}) => Ib(
      ic,
      tip: tip,
      size: 30,
      onTap: f,
      color: danger ? n.bad : on ? n.good : null,
      hoverColor: danger ? n.bad : on ? n.good : null,
      bg: on ? n.good.withValues(alpha: .14) : null,
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      decoration: BoxDecoration(color: color.withValues(alpha: .07), border: Border(bottom: BorderSide(color: n.line))),
      child: Row(children: [
        Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Tooltip(
              message: failed > 0 ? 'Không nối thẳng được tới máy của người đó (thường do khác mạng, NAT chặt). Quản lý nền tảng cài TURN để sửa.' : '',
              child: Row(children: [
                // .sig: 3 vạch 3px cao 4/7/11, sáng hẳn khi đã kết nối
                for (final h in [4.0, 7.0, 11.0])
                  Container(
                    width: 3,
                    height: h,
                    margin: const EdgeInsets.only(right: 2),
                    decoration: BoxDecoration(color: color.withValues(alpha: warn ? .35 : 1), borderRadius: BorderRadius.circular(1)),
                  ),
                const SizedBox(width: 4),
                Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 13))),
              ]),
            ),
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: widget.onOpen,
                child: Row(children: [
                  if (v.recOf(v.chId) != null) RecBadge(v.recOf(v.chId)!, small: true),
                  Flexible(child: Text(dm ? 'Gọi riêng với ${v.nameOf(v.chId)}' : '${v.nameOf(v.chId)} / ${_scope(v.chId)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: n.mut, fontSize: 12))),
                ]),
              ),
            ),
          ]),
        ),
        const SizedBox(width: 4),
        ib(v.cam != null ? 'video' : 'videoOff', v.cam != null ? 'Tắt camera' : 'Bật camera', v.toggleCam, on: v.cam != null),
        const SizedBox(width: 4),
        if (v.canShareScreen) ...[
          ib('screen', v.screen != null ? 'Dừng chia sẻ màn hình' : 'Chia sẻ màn hình', () => openShareMenu(context, widget.store, v), on: v.screen != null),
          const SizedBox(width: 4),
        ],
        ib(_ai != false ? 'wave' : 'waveOff', 'Lọc ồn AI: ${_ai != false ? 'đang bật' : 'đang tắt'}', _toggleAi, on: _ai != false),
        const SizedBox(width: 4),
        ib('hangup', 'Rời phòng thoại', () => v.leave(), danger: true),
      ]),
    );
  }
}

/// Nhãn đỏ ghi âm AI (`.rec-badge` của web): chấm trắng nhấp nháy + "ĐANG GHI ÂM", bản nhỏ "REC" ở danh sách kênh / thẻ thoại.
class RecBadge extends StatefulWidget {
  const RecBadge(this.rec, {super.key, this.small = false});
  final Map<String, dynamic> rec;
  final bool small;
  @override
  State<RecBadge> createState() => _RecBadgeState();
}

class _RecBadgeState extends State<RecBadge> with SingleTickerProviderStateMixin {
  late final _blink = AnimationController(vsync: this, duration: const Duration(milliseconds: 600))..repeat(reverse: true);
  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sm = widget.small;
    final still = MediaQuery.of(context).disableAnimations; // giảm chuyển động: chấm đứng yên
    final dot = Container(width: sm ? 5 : 7, height: sm ? 5 : 7, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle));
    return Tooltip(
      message: 'Đang ghi âm để AI viết biên bản · ${widget.rec['byName'] ?? ''} bật',
      child: Container(
        margin: EdgeInsets.only(right: sm ? 4 : 0),
        padding: EdgeInsets.symmetric(horizontal: sm ? 6 : 8, vertical: sm ? 1 : 2),
        decoration: BoxDecoration(color: context.neo.bad, borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, spacing: 5, children: [
          still ? dot : FadeTransition(opacity: Tween(begin: 1.0, end: .25).animate(CurvedAnimation(parent: _blink, curve: Curves.easeInOut)), child: dot),
          Text(sm ? 'REC' : 'ĐANG GHI ÂM', style: TextStyle(color: Colors.white, fontSize: sm ? 9 : 11, height: 1.3, fontWeight: FontWeight.w800, letterSpacing: sm ? .45 : .55)),
        ]),
      ),
    );
  }
}

/// Biểu tượng nút ghi âm (`.rec-ic`): vòng tròn có chấm đỏ; đang ghi thì thành ô vuông đỏ.
class _RecIc extends StatelessWidget {
  const _RecIc({this.on = false});
  final bool on;
  @override
  Widget build(BuildContext context) {
    final bad = context.neo.bad;
    return Container(
      width: 16,
      height: 16,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(border: Border.all(color: on ? bad : IconTheme.of(context).color!, width: 2), borderRadius: BorderRadius.circular(on ? 4 : 8)),
      child: Container(decoration: BoxDecoration(color: bad, borderRadius: BorderRadius.circular(on ? 2 : 8))),
    );
  }
}

const _purple = Color(0xFFA35BF0); // phòng họp (.meet-chip, .meet-note)
const _hand = Color(0xFFFFC83D); // giơ tay (.hand-pill, .hand-b)
const _glass = Color(0x9E0A0C10); // nhãn trên khung hình: rgba(10,12,16,.62)

/// Màn hình phòng thoại (renderStage của web): phòng chờ khi chưa vào; đã vào thì khung từng người, màn hình chia sẻ, thanh điều khiển.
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
        final rec = voice.recOf(id);
        final phone = MediaQuery.sizeOf(context).width <= 760;
        final dark = Theme.of(context).brightness == Brightness.dark;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            constraints: BoxConstraints(minHeight: phone ? 64 : 0),
            padding: phone ? EdgeInsets.fromLTRB(showBack ? 8 : 58, 12, 12, 12) : const EdgeInsets.symmetric(horizontal: 24, vertical: 14), // 58: chừa nút mở cột kênh (.m-menu)
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: n.line))),
            child: Row(spacing: phone ? 6 : 12, children: [
              if (showBack) Padding(padding: const EdgeInsets.only(right: 4), child: IconBox('chevL', tip: 'Quay lại', onTap: () => Navigator.of(context).maybePop(), size: 40, iconSize: 20, boxed: true, radius: 12, color: n.tx)),
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: meet ? null : Color.alphaBlend(n.good.withValues(alpha: .16), n.card2),
                  gradient: meet ? const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [_purple, Color(0xFF5B6EE8)]) : null,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: NeoIcon(_roomIc(voice, id), size: 20, color: meet ? Colors.white : n.good),
              ),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  // Wrap: chật thì nhãn Phòng họp / ĐANG GHI ÂM xuống dòng, tên phòng không bị cắt (như h1 của web)
                  Wrap(spacing: 6, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text(dm ? 'Cuộc gọi với ${voice.nameOf(id)}' : voice.nameOf(id), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, fontSize: phone ? 17 : 18, height: 1.22)),
                    if (meet)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                        decoration: BoxDecoration(color: _purple.withValues(alpha: .18), borderRadius: BorderRadius.circular(999)),
                        child: const Text('Phòng họp', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFFB88CFF))),
                      ),
                    if (rec != null) RecBadge(rec),
                  ]),
                  const SizedBox(height: 2),
                  Text(
                    '${dm ? 'Gọi riêng' : voice.scopeOf(id)} · $count/${voice.maxPeople} người${rec != null ? ' · ${rec['byName']} bật ghi âm' : ''}${inRoom ? ' · bấm đúp vào khung hình để xem toàn màn hình' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: n.mut, fontSize: 13, height: 1.25),
                  ),
                ]),
              ),
              IconBox(dark ? 'sun' : 'moon', tip: 'Đổi chế độ sáng / tối', onTap: () => store.toggleTheme(dark), boxed: true, size: 40, color: n.tx),
            ]),
          ),
          Expanded(
            child: DecoratedBox(
              // .stage: ánh đỏ rất nhẹ từ trên xuống
              decoration: BoxDecoration(gradient: RadialGradient(center: Alignment.topCenter, radius: 1.2, colors: [n.acc.withValues(alpha: .06), n.acc.withValues(alpha: 0)], stops: const [0, .6])),
              child: inRoom ? _Room(store, voice, id) : _Lobby(store, voice, id),
            ),
          ),
          if (inRoom) _Dock(store, voice, id),
        ]);
      },
    );
  }
}

/// Nút lớn của phòng chờ (.btn.lg).
Widget _lgBtn(String label, String icon, VoidCallback onTap, {bool primary = false}) => Builder(
  builder: (context) {
    final n = context.neo;
    final bg = primary ? n.acc : n.card2;
    return Hover(
      builder: (h) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(color: h ? Color.alphaBlend(Colors.white.withValues(alpha: .06), bg) : bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: primary ? Colors.transparent : n.line)),
          child: Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
            NeoIcon(icon, size: 18, color: primary ? Colors.white : n.tx),
            Text(label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: primary ? Colors.white : n.tx)),
          ]),
        ),
      ),
    );
  },
);

/// Phòng chờ (.lobby): thẻ giữa màn hình, biểu tượng phòng, ai đang ở trong, nút vào.
class _Lobby extends StatefulWidget {
  const _Lobby(this.store, this.voice, this.id);
  final Store store;
  final Voice voice;
  final Object id;
  @override
  State<_Lobby> createState() => _LobbyState();
}

class _LobbyState extends State<_Lobby> {
  bool _ai = true;
  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) => mounted ? setState(() => _ai = p.getBool('voice.ai') ?? true) : null);
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final store = widget.store, voice = widget.voice, id = widget.id;
    final roster = voice.rosterOf(id);
    final meet = voice.isMeeting(id);
    final host = voice.channel(id)?.j['canHost'] == true;
    final card = BoxDecoration(color: n.card, borderRadius: BorderRadius.circular(22), border: Border.all(color: n.line), boxShadow: const [BoxShadow(color: Color(0x2E000000), blurRadius: 50, offset: Offset(0, 20))]);
    Widget wrap(List<Widget> children) => Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 520),
          padding: const EdgeInsets.all(30),
          decoration: card,
          child: Column(mainAxisSize: MainAxisSize.min, children: children),
        ),
      ),
    );
    Widget title(String t) => Padding(padding: const EdgeInsets.fromLTRB(0, 14, 0, 4), child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 24), textAlign: TextAlign.center));
    if (id case final String room) {
      // cuộc gọi riêng chưa vào: đang chờ / đã kết thúc, gọi lại, gọi video, về tin nhắn
      final tid = int.parse(room.substring(3));
      final t = store.dmOf('d:$tid');
      return wrap([
        Avatar(store, t != null ? User(t.other) : User({'id': 0, 'name': voice.nameOf(id)}), size: 76),
        title(voice.nameOf(id)),
        Text(roster.isNotEmpty ? 'Đang chờ trong cuộc gọi' : 'Cuộc gọi đã kết thúc', style: TextStyle(color: n.mut, fontSize: 15)),
        const SizedBox(height: 18),
        Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
          _lgBtn(roster.isNotEmpty ? 'Tham gia' : 'Gọi lại', 'phone', () => voice.startCall(tid), primary: true),
          _lgBtn('Gọi video', 'video', () => voice.startCall(tid, video: true)),
          _lgBtn('Về tin nhắn', 'chat', () {
            Navigator.of(context).maybePop();
            store.go('chat');
            store.open('d:$tid');
          }),
        ]),
      ]);
    }
    final b = const TextStyle(fontWeight: FontWeight.w700);
    return wrap([
      Container(
        width: 76,
        height: 76,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: meet ? const [_purple, Color(0xFF5B6EE8)] : const [Color(0xFF34D399), Color(0xFF0E9F8F)]),
          boxShadow: [BoxShadow(color: meet ? const Color(0x667C4DEB) : const Color(0x6614A38B), blurRadius: 26, offset: const Offset(0, 10))],
        ),
        child: NeoIcon(_roomIc(voice, id), size: 34, color: Colors.white),
      ),
      title(voice.nameOf(id)),
      if (meet)
        Container(
          margin: const EdgeInsets.fromLTRB(0, 12, 0, 4),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(12)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
            Padding(padding: const EdgeInsets.only(top: 2), child: NeoIcon(host ? 'gavel' : 'hand', size: 16, color: _purple)),
            Expanded(
              child: Text.rich(
                host
                    ? TextSpan(children: [const TextSpan(text: 'Bạn là '), TextSpan(text: 'người chủ trì', style: b), const TextSpan(text: ': vào là nói được ngay, cho phép hoặc mời xuống người phát biểu.')])
                    : TextSpan(children: [const TextSpan(text: 'Phòng họp có chủ trì: bạn vào ở '), TextSpan(text: 'chế độ nghe', style: b), const TextSpan(text: ' (mic tắt). Bấm "Giơ tay" để xin phát biểu.')]),
                style: const TextStyle(fontSize: 13, height: 1.5),
              ),
            ),
          ]),
        ),
      Text(roster.isEmpty ? 'Chưa có ai trong phòng. Vào trước để mọi người thấy.' : '${roster.length} người đang trong phòng', textAlign: TextAlign.center, style: TextStyle(color: n.mut, fontSize: 15)),
      if (roster.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (final r in roster.take(8))
              Align(
                widthFactor: 34 / 50, // chồng lên nhau 10px (.stack.big)
                child: Tooltip(
                  message: store.userById(r['userId'] as int).name,
                  child: Container(decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: n.card, width: 3)), child: Avatar(store, store.userById(r['userId'] as int), size: 44)),
                ),
              ),
          ]),
        ),
      const SizedBox(height: 18),
      Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
        _lgBtn('Vào phòng', 'mic', () => voice.join(id), primary: true),
        _lgBtn('Vào và bật camera', 'video', () => voice.join(id, withCam: true)),
      ]),
      const SizedBox(height: 14),
      Text('Lọc ồn AI: ${_ai ? 'đang bật' : 'đang tắt'} · đổi micro, camera ở Cài đặt › Giọng nói và video', textAlign: TextAlign.center, style: TextStyle(color: n.faint, fontSize: 12)),
    ]);
  }
}

/// [n] người -> (cột, hàng), giống web GRID.
(int, int) _grid(int n) => n <= 1 ? (1, 1) : n == 2 ? (2, 1) : n <= 4 ? (2, 2) : n <= 6 ? (3, 2) : n <= 9 ? (3, 3) : (4, (n / 4).ceil());

/// Trong phòng: lưới khung 16:9 vừa khít chỗ trống; có người chia sẻ màn hình thì màn hình lớn ở trên, khung người thành dải nhỏ bên dưới.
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
    const gap = 10.0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (screens.isNotEmpty) ...[
          Expanded(child: _Screens(store, voice, screens)),
          const SizedBox(height: 12),
          SizedBox(
            height: 112.5,
            child: Center(
              child: ListView(shrinkWrap: true, scrollDirection: Axis.horizontal, children: [
                for (final (i, r) in items.indexed) Padding(padding: EdgeInsets.only(left: i == 0 ? 0 : gap), child: SizedBox(width: 200, child: _Tile(store, voice, r, meet: meet, compact: true))),
              ]),
            ),
          ),
        ] else
          Expanded(
            child: items.isEmpty
                ? Center(child: Text('Chưa có người phát biểu. Chờ người chủ trì vào phòng.', style: TextStyle(color: n.mut)))
                : LayoutBuilder(builder: (context, box) {
                    final (cols, rows) = _grid(items.length);
                    final byW = (box.maxWidth - gap * (cols - 1)) / cols;
                    final byH = (box.maxHeight - gap * (rows - 1)) / rows * 16 / 9;
                    final w = byW < byH ? byW : byH;
                    return Center(
                      child: Column(mainAxisSize: MainAxisSize.min, spacing: gap, children: [
                        for (var y = 0; y < rows; y++)
                          Row(mainAxisSize: MainAxisSize.min, spacing: gap, children: [
                            for (var x = 0; x < cols; x++) SizedBox(width: w, height: w * 9 / 16, child: y * cols + x < items.length ? _Tile(store, voice, items[y * cols + x], meet: meet, small: items.length > 6) : null),
                          ]),
                      ]),
                    );
                  }),
          ),
        if (audience.isNotEmpty) ...[const SizedBox(height: 12), _Audience(store, voice, audience)],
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
          SafeArea(child: Padding(padding: const EdgeInsets.all(8), child: IconBox('x', tip: 'Thoát toàn màn hình', size: 40, iconSize: 22, color: Colors.white, onTap: () => Navigator.of(c).pop()))),
        ]),
      ),
    ),
  ),
);

/// Nhãn nhỏ trên khung (.vt-tag): nền kính tối, chữ xanh ngọc (cảnh báo: vàng).
Widget _vtTag(String text, {String? icon, Color color = const Color(0xFF7EF0C8), Color bg = const Color(0x990A0C10)}) => Container(
  padding: text.isEmpty ? const EdgeInsets.all(4) : const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
  decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(text.isEmpty ? 8 : 7)),
  child: Row(mainAxisSize: MainAxisSize.min, spacing: 3, children: [
    if (icon != null) NeoIcon(icon, size: text.isEmpty ? 14 : 13, stroke: 2.6, color: color),
    if (text.isNotEmpty) Text(text, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: color, height: 1.2)),
  ]),
);

/// Nhãn đỏ "TRỰC TIẾP" (.live).
class _Live extends StatelessWidget {
  const _Live();
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(6, 4, 6, 3),
    decoration: BoxDecoration(color: context.neo.bad, borderRadius: BorderRadius.circular(5)),
    child: const Text('TRỰC TIẾP', style: TextStyle(fontSize: 10, height: 1, fontWeight: FontWeight.w800, letterSpacing: .4, color: Colors.white)),
  );
}

/// Một người trong phòng (.vtile): nền chuyển sắc theo màu người đó, ảnh giữa, tên dưới trái, nhãn trên phải.
class _Tile extends StatelessWidget {
  const _Tile(this.store, this.voice, this.r, {required this.meet, this.compact = false, this.small = false});
  final Store store;
  final Voice voice;
  final Map<String, dynamic> r;
  final bool meet, compact, small;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final v = voice;
    final uid = r['userId'] as int;
    final mine = uid == v.myId;
    final u = store.userById(uid);
    final muted = mine ? v.muted || v.deafened || v.noMic : r['muted'] == true;
    final deaf = mine ? v.deafened : r['deafened'] == true;
    final link = mine ? 'connected' : v.linkOf(uid);
    final camR = v.renderer('cam$uid', v.camOf(uid));
    final talking = v.speaking.contains(uid);
    final hostTools = v.amHost && meet && !mine && r['host'] != true;
    final tint = avColors[u.id % avColors.length];
    final face = compact ? 44.0 : (small ? 56.0 : 80.0);
    return GestureDetector(
      onSecondaryTapUp: (d) => showVoiceUserMenu(context, store, v, uid, at: d.globalPosition),
      onLongPressStart: (d) => showVoiceUserMenu(context, store, v, uid, at: d.globalPosition),
      onDoubleTap: camR == null ? null : () => _fullscreen(context, camR, mirror: mine && v.mirrorSelf),
      child: Hover(
        cursor: MouseCursor.defer,
        builder: (h) => Container(
          clipBehavior: Clip.antiAlias,
          foregroundDecoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: talking ? Border.all(color: n.good, width: 3) : null),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: LinearGradient(begin: const Alignment(-.57, -.82), end: const Alignment(.57, .82), colors: [Color.lerp(const Color(0xFF11141A), tint, .55)!, Color.lerp(const Color(0xFF0B0D11), tint, .18)!]),
          ),
          child: Stack(fit: StackFit.expand, children: [
            if (camR != null)
              RTCVideoView(camR, mirror: mine && v.mirrorSelf, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)
            else
              Center(
                child: DecoratedBox(
                  decoration: const BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0x59000000), blurRadius: 26, offset: Offset(0, 8))]),
                  child: Avatar(store, u, size: face),
                ),
              ),
            Positioned(
              left: 10,
              bottom: 10,
              right: 10,
              child: Align(
                alignment: Alignment.bottomLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(color: _glass, borderRadius: BorderRadius.circular(10)),
                  child: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
                    Flexible(child: Text('${u.name}${mine ? ' (bạn)' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700))),
                    if (roleStyles.containsKey(u.position)) RoleIcon(u.position, size: 15),
                    if (muted) const Tooltip(message: 'Đã tắt micro', child: NeoIcon('micOff', size: 14, color: Color(0xFFFF6B6B))),
                    if (deaf) const Tooltip(message: 'Đã tắt loa', child: NeoIcon('headOff', size: 14, color: Color(0xFFFF6B6B))),
                  ]),
                ),
              ),
            ),
            Positioned(
              right: 10,
              top: 10,
              child: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
                if (r['host'] == true && meet) _vtTag('Chủ trì', icon: 'gavel', color: const Color(0xFFE2C6FF), bg: const Color(0xB3502890)),
                if (r['ai'] == true) Tooltip(message: 'Đang dùng lọc ồn AI', child: _vtTag('', icon: 'wave')),
                if (r['screen'] == true) const _Live(),
                if (link != 'connected') _vtTag(link == 'lost' ? 'Không nối được' : 'Đang kết nối…', color: const Color(0xFFFFD27A)),
                if (!mine && v.flag('umute', uid)) Tooltip(message: 'Bạn đã tắt tiếng người này trên máy mình', child: _vtTag('Đã tắt tiếng', icon: 'volOff')),
              ]),
            ),
            if (hostTools && !compact)
              Positioned(
                left: 10,
                top: 10,
                child: AnimatedOpacity(
                  opacity: h ? 1 : 0,
                  duration: const Duration(milliseconds: 150),
                  child: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
                    _Mini('micOff', 'Tắt mic người này', () => v.mod('mute', uid)),
                    _Mini('hand', 'Mời về chế độ nghe', () => v.mod('revoke', uid), label: 'Mời xuống', color: Color.lerp(n.bad, Colors.black, .15)),
                  ]),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Nút nhỏ trên khung / người nghe (.mini).
class _Mini extends StatelessWidget {
  const _Mini(this.icon, this.tip, this.onTap, {this.label, this.color, this.fg = Colors.white, this.height = 28});
  final String icon;
  final String tip;
  final VoidCallback onTap;
  final String? label;
  final Color? color;
  final Color fg;
  final double height;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: tip,
    child: Hover(
      builder: (h) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: height,
          constraints: BoxConstraints(minWidth: height),
          padding: EdgeInsets.symmetric(horizontal: height < 28 ? 6 : 8),
          decoration: BoxDecoration(color: color ?? Color.fromRGBO(10, 12, 16, h ? .9 : .7), borderRadius: BorderRadius.circular(8)),
          child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, spacing: 4, children: [
            NeoIcon(icon, size: 14, color: fg),
            if (label != null) Text(label!, style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w700)),
          ]),
        ),
      ),
    ),
  );
}

/// Màn hình đang chia sẻ (.feature): một màn lớn, các màn khác thu nhỏ thành dải bên dưới (bấm để đổi).
class _Screens extends StatelessWidget {
  const _Screens(this.store, this.voice, this.uids);
  final Store store;
  final Voice voice;
  final List<int> uids;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final foc = uids.contains(voice.focus) ? voice.focus! : uids.first;
    final others = uids.where((u) => u != foc).toList();
    final tw = (MediaQuery.sizeOf(context).width * .16).clamp(140.0, 220.0);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 10, children: [
      Expanded(child: _ScreenView(store, voice, foc)),
      if (others.isNotEmpty)
        SizedBox(
          height: tw * 9 / 16 + 4,
          child: Center(
            child: ListView(shrinkWrap: true, scrollDirection: Axis.horizontal, children: [
              for (final (i, uid) in others.indexed)
                Padding(
                  padding: EdgeInsets.fromLTRB(i == 0 ? 2 : 10, 2, 0, 2),
                  child: Tooltip(
                    message: 'Xem lớn màn hình của ${uid == voice.myId ? 'bạn' : store.userById(uid).name}',
                    child: Hover(
                      builder: (h) => GestureDetector(
                        onTap: () => voice.setFocus(uid),
                        child: Opacity(
                          opacity: h ? 1 : .85,
                          child: Container(
                            width: tw,
                            clipBehavior: Clip.antiAlias,
                            foregroundDecoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: h ? Border.all(color: n.acc, width: 2) : null),
                            decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(12)),
                            child: Stack(fit: StackFit.expand, children: [
                              if (voice.renderer('scr$uid', voice.screenOf(uid)) case final r?) RTCVideoView(r),
                              Positioned(
                                left: 6,
                                bottom: 6,
                                right: 6,
                                child: Align(
                                  alignment: Alignment.bottomLeft,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: .6), borderRadius: BorderRadius.circular(8)),
                                    child: Row(mainAxisSize: MainAxisSize.min, spacing: 5, children: [
                                      const _Live(),
                                      Flexible(child: Text(uid == voice.myId ? 'Bạn' : store.userById(uid).name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600))),
                                    ]),
                                  ),
                                ),
                              ),
                            ]),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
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
    const glass = Color(0xA80A0C10); // rgba(10,12,16,.66)
    return GestureDetector(
      onDoubleTap: r == null ? null : () => _fullscreen(context, r),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(16)),
        child: Stack(fit: StackFit.expand, children: [
          if (r != null) RTCVideoView(r) else const Center(child: CircularProgressIndicator()),
          Positioned(
            right: 10,
            top: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: glass, borderRadius: BorderRadius.circular(9)),
              child: Text(stat ?? 'Đang đo chất lượng…', style: TextStyle(color: v.sstatWarn.contains(uid) ? const Color(0xFFFFD27A) : const Color(0xFF9EF0C8), fontSize: 12, fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()])),
            ),
          ),
          if (mine && v.shareQ != null)
            Positioned(
              left: 10,
              top: 10,
              child: Builder(
                builder: (c) => Hover(
                  builder: (h) => GestureDetector(
                    onTap: () => openShareMenu(c, store, v),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(color: h ? const Color(0xD90A0C10) : glass, borderRadius: BorderRadius.circular(9)),
                      child: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
                        const NeoIcon('gear', size: 14, color: Colors.white),
                        Text(v.shareQ!.sub, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            left: 10,
            bottom: 10,
            right: mine ? 10 : 260,
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: Colors.black.withValues(alpha: .6), borderRadius: BorderRadius.circular(8)),
                child: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
                  const _Live(),
                  Flexible(
                    child: Text(
                      mine ? 'Bạn đang chia sẻ màn hình${hasAudio ? ' · có âm thanh máy' : ' · không có âm thanh'}' : '$name đang chia sẻ màn hình',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                  ),
                ]),
              ),
            ),
          ),
          if (!mine) Positioned(right: 10, bottom: 10, child: _ScreenVolume(v, uid, hasAudio)),
        ]),
      ),
    );
  }
}

/// Thanh trượt gọn (input range của web): vạch mảnh màu nhấn, nút tròn nhỏ.
Widget _range(BuildContext context, int value, ValueChanged<double> onChanged, {double? width}) {
  final n = context.neo;
  final s = SliderTheme(
    data: SliderThemeData(
      trackHeight: 4,
      activeTrackColor: n.acc,
      inactiveTrackColor: n.line,
      thumbColor: n.acc,
      overlayShape: SliderComponentShape.noOverlay,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
      showValueIndicator: ShowValueIndicator.never,
    ),
    child: Slider(value: value.toDouble().clamp(0, 200), max: 200, divisions: 40, onChanged: onChanged),
  );
  return width == null ? s : SizedBox(width: width, child: s);
}

/// Âm lượng màn hình đang xem (.scr-vol; chỉ khi người chia sẻ gửi kèm âm thanh máy).
class _ScreenVolume extends StatelessWidget {
  const _ScreenVolume(this.v, this.uid, this.hasAudio);
  final Voice v;
  final int uid;
  final bool hasAudio;
  @override
  Widget build(BuildContext context) {
    final box = BoxDecoration(color: const Color(0xA80A0C10), borderRadius: BorderRadius.circular(10));
    if (!hasAudio) {
      return Tooltip(
        message: 'Người chia sẻ không gửi kèm âm thanh máy',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: box,
          child: const Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
            NeoIcon('volOff', size: 16, color: Colors.white70),
            Text('Không có âm thanh', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
          ]),
        ),
      );
    }
    final muted = v.flag('smute', uid);
    final val = muted ? 0 : v.vol('svol', uid);
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
      decoration: box,
      child: Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
        IconBox(muted || val == 0 ? 'volOff' : 'speaker', tip: muted ? 'Bật tiếng' : 'Tắt tiếng', color: Colors.white, onTap: () => v.setPref('smute', uid, !muted)),
        _range(context, val, (x) {
          if (muted && x > 0) v.setPref('smute', uid, false);
          v.setVol('svol', uid, x.round());
        }, width: (MediaQuery.sizeOf(context).width * .18).clamp(60.0, 140.0)),
        SizedBox(width: 34, child: Text('$val%', textAlign: TextAlign.right, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()]))),
      ]),
    );
  }
}

/// Phòng họp: người nghe (.audience), ai giơ tay trước đứng trước; chủ trì có nút cho / không cho phát biểu.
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
      padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: n.line))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(spacing: 8, children: [
          NeoIcon('users', size: 15, color: n.faint),
          Text('NGƯỜI NGHE · ${list.length}', style: TextStyle(color: n.faint, fontWeight: FontWeight.w800, fontSize: 12, letterSpacing: .6)),
          if (hands > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: _hand, borderRadius: BorderRadius.circular(9)),
              child: Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: [
                const NeoIcon('hand', size: 13, color: Color(0xFF1C1404)),
                Text('$hands người giơ tay', style: const TextStyle(fontSize: 12, color: Color(0xFF1C1404), fontWeight: FontWeight.w700)),
              ]),
            ),
        ]),
        const SizedBox(height: 8),
        SizedBox(
          height: host ? 114 : 86,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final (i, r) in list.indexed)
              Builder(builder: (context) {
                final uid = r['userId'] as int;
                final up = ((r['hand'] ?? 0) as num) > 0;
                return GestureDetector(
                  onSecondaryTapUp: (d) => showVoiceUserMenu(context, store, voice, uid, at: d.globalPosition),
                  onLongPressStart: (d) => showVoiceUserMenu(context, store, voice, uid, at: d.globalPosition),
                  child: Container(
                    width: 96,
                    margin: const EdgeInsets.only(right: 8, bottom: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                    decoration: BoxDecoration(
                      color: up ? Color.alphaBlend(_hand.withValues(alpha: .10), n.card) : n.card,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: up ? _hand : n.line),
                    ),
                    child: Column(spacing: 5, children: [
                      Stack(clipBehavior: Clip.none, children: [
                        Avatar(store, store.userById(uid), size: 40),
                        if (up)
                          Positioned(
                            right: -8,
                            top: -6,
                            child: Container(
                              height: 20,
                              padding: const EdgeInsets.symmetric(horizontal: 5),
                              decoration: BoxDecoration(color: _hand, borderRadius: BorderRadius.circular(10), border: Border.all(color: n.card, width: 2)),
                              child: Row(mainAxisSize: MainAxisSize.min, spacing: 1, children: [
                                const NeoIcon('hand', size: 12, stroke: 2.2, color: Color(0xFF1C1404)),
                                Text('${i + 1}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF1C1404), height: 1)),
                              ]),
                            ),
                          ),
                      ]),
                      Text('${store.userById(uid).name}${uid == voice.myId ? ' (bạn)' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      if (host)
                        Row(mainAxisAlignment: MainAxisAlignment.center, spacing: 4, children: [
                          if (up) ...[
                            _Mini('check', 'Cho phát biểu', () => voice.mod('allow', uid), color: n.good, height: 24),
                            _Mini('x', 'Từ chối', () => voice.mod('deny', uid), color: n.bad, height: 24),
                          ] else
                            _Mini('mic', 'Mời phát biểu', () => voice.mod('allow', uid), color: n.card2, fg: n.tx, height: 24),
                        ]),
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

/// Thanh điều khiển nổi dưới phòng (.vdock): [mic / giơ tay, camera, chia sẻ ▾, điều hành ▾] | [lọc ồn, loa, cài đặt] | [rời phòng].
class _Dock extends StatefulWidget {
  const _Dock(this.store, this.voice, this.id);
  final Store store;
  final Voice voice;
  final Object id;
  @override
  State<_Dock> createState() => _DockState();
}

class _DockState extends State<_Dock> {
  bool _ai = true;
  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) => mounted ? setState(() => _ai = p.getBool('voice.ai') ?? true) : null);
  }

  Future<void> _toggleAi() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('voice.ai', !_ai);
    if (mounted) setState(() => _ai = !_ai);
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final v = widget.voice;
    final store = widget.store;
    final muted = v.muted || v.deafened || v.noMic;
    final meet = v.isMeeting(widget.id);
    final cfg = meet ? v.cfgOf(widget.id) : const <String, dynamic>{};
    final myHand = ((v.member(v.myId)?['hand'] ?? 0) as num) > 0;
    final canShare = v.amSpeaker && (cfg['hostShare'] != true || v.amHost);
    final w = MediaQuery.sizeOf(context).width;
    final compact = w <= 980;
    final sep = Container(width: 1, height: 40, color: n.line, margin: const EdgeInsets.symmetric(horizontal: 4));
    final g1 = [
      if (v.amSpeaker)
        _Cb(muted ? 'micOff' : 'mic', muted ? 'Bật mic' : 'Tắt mic', muted ? 'Bật micro' : 'Tắt micro', (_) => v.toggleMute(), off: muted, compact: compact)
      else if (cfg['noHands'] == true && !myHand)
        _Cb('hand', 'Đã tắt giơ tay', 'Người chủ trì đang tắt giơ tay', (_) => v.toast('Người chủ trì đang tắt giơ tay'), off: true, compact: compact)
      else
        _Cb('hand', myHand ? 'Hạ tay' : 'Giơ tay', myHand ? 'Hạ tay' : 'Giơ tay xin phát biểu', (_) => v.raiseHand(), on: myHand, compact: compact),
      _Cb(v.cam != null ? 'video' : 'videoOff', v.cam != null ? 'Tắt camera' : 'Bật camera', v.cam != null ? 'Tắt camera' : 'Bật camera', (_) => v.toggleCam(), on: v.cam != null, compact: compact),
      if (canShare)
        _Cb('screen', v.screen != null ? '${v.shareQ?.name ?? ''} ▾' : 'Chia sẻ ▾', v.screen != null ? 'Đổi chất lượng hoặc dừng chia sẻ' : 'Chia sẻ màn hình (chọn chất lượng)', (c) => openShareMenu(c, store, v), on: v.screen != null, compact: compact),
      if (meet && v.amHost) _Cb('gavel', 'Điều hành ▾', 'Cài đặt phòng họp và quyền của người chủ trì', (c) => _hostMenu(c, v), compact: compact),
      if (v.recOf(widget.id) != null ? v.canRecStop(widget.id) : v.canRecStart(widget.id))
        v.recOf(widget.id) != null
            ? _Cb('', 'Dừng ghi âm', 'Dừng ghi âm: trợ lý AI sẽ viết biên bản', (_) => v.toggleRec(), off: true, compact: compact, glyph: const _RecIc(on: true))
            : _Cb('', 'Ghi âm AI', 'Ghi âm cuộc họp để trợ lý AI viết biên bản', (_) => v.toggleRec(), compact: compact, glyph: const _RecIc()),
    ];
    final g2 = [
      _Cb(_ai ? 'wave' : 'waveOff', _ai ? 'Lọc ồn: bật' : 'Lọc ồn: tắt', 'Lọc ồn AI (RNNoise)', (_) => _toggleAi(), on: _ai, compact: compact),
      _Cb(v.deafened ? 'headOff' : 'head', v.deafened ? 'Bật loa' : 'Tắt loa', v.deafened ? 'Bật âm thanh' : 'Tắt âm thanh', (_) => v.toggleDeafen(), off: v.deafened, compact: compact),
      _Cb('gear', 'Cài đặt', 'Cài đặt giọng nói và video', (_) => showDialog(context: context, builder: (_) => _VoiceSettings(v)), compact: compact),
    ];
    final leave = _Cb('hangup', 'Rời phòng', 'Rời phòng', (_) => v.leave(), leave: true, compact: compact);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
        child: Center(
          child: Container(
            width: w <= 760 ? double.infinity : null, // điện thoại: thanh rộng hết, các nhóm tự xuống dòng
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(color: n.card, borderRadius: BorderRadius.circular(22), border: Border.all(color: n.line), boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 34, offset: Offset(0, 12))]),
            child: w <= 760
                ? Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, runSpacing: 6, children: [
                    Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: g1),
                    sep,
                    Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: g2),
                    sep,
                    leave,
                  ])
                : Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
                    Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: g1),
                    sep,
                    Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: g2),
                    sep,
                    leave,
                  ]),
          ),
        ),
      ),
    );
  }
}

/// Một nút của thanh điều khiển (.cb): vòng tròn 46 + nhãn nhỏ; bật xanh, tắt đỏ, rời phòng là viên đỏ.
class _Cb extends StatelessWidget {
  const _Cb(this.icon, this.label, this.tip, this.onTap, {this.on = false, this.off = false, this.leave = false, this.compact = false, this.glyph});
  final String icon, label, tip;
  final Widget? glyph; // thay biểu tượng (nút ghi âm AI)
  final void Function(BuildContext anchor) onTap;
  final bool on, off, leave, compact;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Tooltip(
      message: tip,
      child: Semantics(
        button: true,
        toggled: on || off,
        label: label,
        child: Hover(
          builder: (h) {
            final bg = leave
                ? (h ? Color.lerp(n.bad, Colors.black, .15)! : n.bad)
                : on
                ? Color.alphaBlend(n.good.withValues(alpha: .20), n.card2)
                : off
                ? Color.alphaBlend(n.bad.withValues(alpha: .18), n.card2)
                : (h ? Color.alphaBlend(n.tx.withValues(alpha: .12), n.card2) : n.card2);
            final fg = leave ? Colors.white : (on ? n.good : (off ? n.bad : n.tx));
            return GestureDetector(
              onTap: () => onTap(context),
              child: Container(
                constraints: BoxConstraints(minWidth: compact ? 56 : 72),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                child: Column(mainAxisSize: MainAxisSize.min, spacing: 4, children: [
                  Container(width: leave ? 60 : 46, height: 46, alignment: Alignment.center, decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(23)), child: IconTheme(data: IconThemeData(color: fg), child: glyph ?? NeoIcon(icon, size: 22, color: fg))),
                  if (!compact) Text(label, maxLines: 1, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: n.mut)),
                ]),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Bảng nổi cạnh nút vừa bấm (.qmenu): canh giữa nút, ở trên nếu đủ chỗ, không thì ở dưới; bấm ra ngoài là đóng.
Future<T?> _popNear<T>(BuildContext anchor, Widget Function(BuildContext) builder, {Offset? at}) {
  final box = anchor.findRenderObject();
  final r = at != null ? Rect.fromLTWH(at.dx, at.dy, 0, 0) : (box is RenderBox && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : null);
  return showGeneralDialog<T>(
    context: anchor,
    barrierDismissible: true,
    barrierLabel: 'Đóng',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 160),
    transitionBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: .94, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutBack)), child: child)),
    pageBuilder: (c, _, _) => CustomSingleChildLayout(delegate: _NearDelegate(r, at != null), child: builder(c)),
  );
}

class _NearDelegate extends SingleChildLayoutDelegate {
  _NearDelegate(this.r, this.atPoint);
  final Rect? r;
  final bool atPoint; // menu chuột phải: góc trên trái tại con trỏ
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) => BoxConstraints(maxWidth: c.maxWidth - 20, maxHeight: c.maxHeight - 20);
  @override
  Offset getPositionForChild(Size size, Size child) {
    final r = this.r ?? Rect.fromCenter(center: size.center(Offset.zero), width: 0, height: 0);
    double clampX(double x) => x.clamp(10, (size.width - child.width - 10).clamp(10, double.infinity));
    double clampY(double y) => y.clamp(10, (size.height - child.height - 10).clamp(10, double.infinity));
    if (atPoint) return Offset(clampX(r.left), clampY(r.top));
    final x = clampX(r.center.dx - child.width / 2);
    final y = r.top - child.height - 10 > 10 ? r.top - child.height - 10 : clampY(r.bottom + 10);
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_NearDelegate old) => old.r != r;
}

/// Khung thẻ của bảng nổi (.qmenu / .umenu).
Widget _menuCard(BuildContext context, {required double width, required Widget child, EdgeInsets padding = const EdgeInsets.fromLTRB(12, 10, 12, 12), double radius = 16}) {
  final n = context.neo;
  return Material(
    color: n.card,
    elevation: 20,
    shadowColor: Colors.black,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius), side: BorderSide(color: n.line)),
    child: SizedBox(width: width, child: SingleChildScrollView(padding: padding, child: child)),
  );
}

/// Tiêu đề bảng nổi (.qm-h).
Widget _qmH(BuildContext context, String t, {String? icon}) {
  final n = context.neo;
  return Padding(
    padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
    child: Row(spacing: 6, children: [
      if (icon != null) NeoIcon(icon, size: 16, color: n.faint),
      Text(t.toUpperCase(), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: .72, color: n.faint)),
    ]),
  );
}

/// Một dòng bật / tắt (.hm-tg): chữ đậm + mô tả, công tắc bên phải.
Widget _toggleRow(BuildContext context, bool on, String title, String sub, ValueChanged<bool> set, {bool last = false}) {
  final n = context.neo;
  return GestureDetector(
    onTap: () => set(!on),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
      decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: n.line))),
      child: Row(spacing: 12, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 2, children: [
            Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            Text(sub, style: TextStyle(fontSize: 12, color: n.mut)),
          ]),
        ),
        Switch(value: on, onChanged: set),
      ]),
    ),
  );
}

/// Chia sẻ màn hình: chọn chất lượng (giới hạn theo gói) trong bảng nổi, rồi chọn màn hình / cửa sổ (máy tính).
Future<void> openShareMenu(BuildContext context, Store store, Voice v) async {
  final no = v.shareBlocked();
  if (no != null) return v.toast(no);
  final q = await _popNear<ShareQ>(context, (_) => _ShareMenu(store, v));
  if (q == null || !context.mounted) return;
  if (v.screen != null) return v.changeScreenQuality(q);
  DesktopCapturerSource? src;
  if (v.desktopPicker) {
    src = await showDialog<DesktopCapturerSource>(context: context, builder: (_) => _SourcePicker(v));
    if (src == null) return;
  }
  await v.startScreen(q, source: src);
}

class _ShareMenu extends StatefulWidget {
  const _ShareMenu(this.store, this.v);
  final Store store;
  final Voice v;
  @override
  State<_ShareMenu> createState() => _ShareMenuState();
}

class _ShareMenuState extends State<_ShareMenu> {
  late ShareQ q = widget.v.shareQ ?? widget.v.shareCfg();
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final v = widget.v;
    final (lh, lf) = v.shareLimit;
    final scr = Voice.screenLabel(Voice.screenH);
    final viewers = (v.rosterOf(v.chId).length - 1).clamp(1, 99);
    // .qseg: các ô bằng nhau trên nền card2; ô chọn nổi lên nền card, chữ màu nhấn; ô khoá mờ + ổ khoá vàng
    // locked: tên gói cần có (ổ khoá vàng); over: lý do khác làm mờ (vd. cao hơn màn hình thật)
    Widget seg<T>(String label, List<(T, String, String, String?, String?)> opts, T cur, void Function(T) pick) => Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 6, children: [
        Text(label, style: TextStyle(color: n.mut, fontSize: 12, fontWeight: FontWeight.w700)),
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(12)),
          child: Row(spacing: 4, children: [
            for (final (val, title, sub, locked, over) in opts)
              Expanded(
                child: Tooltip(
                  message: locked != null ? 'Cần gói $locked' : over ?? '',
                  child: Hover(
                    cursor: locked == null && over == null ? SystemMouseCursors.click : SystemMouseCursors.forbidden,
                    builder: (h) {
                      final on = val == cur;
                      final off = locked != null || over != null;
                      return GestureDetector(
                        onTap: off ? null : () => pick(val),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 46),
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
                          decoration: BoxDecoration(
                            color: on ? n.card : (h && !off ? n.tx.withValues(alpha: .07) : null),
                            borderRadius: BorderRadius.circular(9),
                            boxShadow: on ? const [BoxShadow(color: Color(0x40000000), blurRadius: 4, offset: Offset(0, 1))] : null,
                          ),
                          child: Stack(children: [
                            Center(
                              child: Column(mainAxisSize: MainAxisSize.min, spacing: 1, children: [
                                Opacity(opacity: off ? .55 : 1, child: Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: off ? n.faint : (on ? n.acct : n.tx)))),
                                if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: n.mut)),
                              ]),
                            ),
                            if (locked != null) Positioned(top: 0, right: 2, child: NeoIcon('lock', size: 13, color: n.warn)),
                          ]),
                        ),
                      );
                    },
                  ),
                ),
              ),
          ]),
        ),
      ]),
    );
    final heavy = q.heavy;
    return _menuCard(
      context,
      width: 380,
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _qmH(context, v.screen != null ? 'Đổi chất lượng chia sẻ' : 'Chia sẻ màn hình'),
        seg<int>('Độ phân giải', [
          for (final e in ShareQ.sizes.entries)
            (e.key, e.value.$3, e.key == 1440 ? '1440p' : '', e.key > lh ? Voice.planFor(e.key, 30) : null, Voice.fitsScreen(e.key) ? null : 'Màn hình của bạn là $scr, chọn cao hơn cũng chỉ ra $scr'),
        ], q.res, (x) => setState(() => q = ShareQ(x, q.fps, q.hint))),
        if (!Voice.fitsScreen(1440))
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 0, 2, 10),
            child: Row(spacing: 6, children: [
              NeoIcon('screen', size: 14, color: n.mut),
              Text('Màn hình của bạn là $scr', style: TextStyle(color: n.mut, fontSize: 12)),
            ]),
          ),
        seg<int>('Khung hình', [for (final f in ShareQ.rates) (f, '$f', 'hình/giây', f > lf ? Voice.planFor(720, f) : null, null)], q.fps, (x) => setState(() => q = ShareQ(q.res, x, q.hint))),
        seg<String>('Ưu tiên', [('text', 'Nét chữ', 'tài liệu, code', null, null), ('motion', 'Mượt', 'video, game', null, null)], q.hint, (x) => setState(() => q = ShareQ(q.res, q.fps, x))),
        if (v.shareCapNote case final note?)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(color: n.warn.withValues(alpha: .12), borderRadius: BorderRadius.circular(10)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
              NeoIcon('alert', size: 14, color: n.warn),
              Expanded(child: Text(note, style: TextStyle(color: n.tx, fontSize: 12, height: 1.4))),
            ]),
          ),
        if (v.screen == null && v.desktopPicker)
          _toggleRow(context, v.shareAudio, 'Kèm âm thanh máy', 'Chỉ khi chọn chia sẻ cả màn hình (không áp dụng cho một cửa sổ). Nếu người khác nghe vọng lại giọng mình thì tắt mục này.', (x) => setState(() => v.shareAudio = x), last: true),
        Container(
          margin: const EdgeInsets.only(top: 2),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(12)),
          child: Row(spacing: 12, children: [
            Container(
              width: 52,
              height: 44,
              decoration: BoxDecoration(
                color: heavy ? null : n.card2,
                gradient: heavy ? const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF7C5CFF), Color(0xFFE0398F)]) : null,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(ShareQ.sizes[q.res]!.$3, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, height: 1.05, color: heavy ? Colors.white : n.tx)),
                Text('${q.fps}', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: heavy ? Colors.white.withValues(alpha: .85) : n.mut)),
              ]),
            ),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 1, children: [
                Text(q.sub, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                Text('≈ ${q.mbps} Mbps mỗi người xem${viewers > 1 ? ' · $viewers người ≈ ${(q.mbps * viewers).toStringAsFixed(1)} Mbps tải lên' : ''}', style: TextStyle(color: n.faint, fontSize: 11)),
              ]),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 10, 2, 0),
          child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, runSpacing: 4, children: [
            NeoIcon('plan', size: 14, color: n.mut),
            Text('Gói ${widget.store.company['planName'] ?? ''}: tối đa ${ShareQ.sizes[lh]?.$3 ?? '${lh}p'} $lf hình/giây', style: TextStyle(color: n.mut, fontSize: 12)),
            if (lh < 1440 || lf < 60)
              GestureDetector(
                onTap: () {
                  Navigator.pop(context);
                  widget.store.go('plan');
                },
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Text('· nâng gói để mở ${lh < 1080 ? '1080p, ' : ''}1080p 60 và 2K', style: TextStyle(color: n.acct, fontSize: 12, fontWeight: FontWeight.w700, decoration: TextDecoration.underline, decorationColor: n.acct)),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 12),
        Row(spacing: 8, children: [
          Expanded(child: WebBtn(v.screen != null ? 'Áp dụng' : 'Bắt đầu chia sẻ', icon: v.screen != null ? null : 'screen', primary: true, onTap: () => Navigator.pop(context, q))),
          if (v.screen != null)
            Expanded(
              child: WebBtn('Dừng chia sẻ', fg: n.bad, onTap: () {
                Navigator.pop(context);
                v.stopScreen();
              }),
            ),
        ]),
      ]),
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
                              child: s.thumbnail != null && s.thumbnail!.isNotEmpty ? Image.memory(s.thumbnail!, fit: BoxFit.contain, gaplessPlayback: true) : Center(child: NeoIcon(type == SourceType.Screen ? 'screen' : 'grid', size: 40, color: n.faint)),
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

/// Bảng điều hành phòng họp của người chủ trì (.hostmenu; giữ tới khi phòng trống).
void _hostMenu(BuildContext context, Voice v) => _popNear<void>(
  context,
  (c) => ListenableBuilder(
    listenable: v,
    builder: (c, _) {
      if (!v.amHost) return const SizedBox.shrink();
      final n = c.neo;
      final cfg = v.cfgOf(v.chId);
      final roster = v.rosterOf(v.chId);
      final listen = roster.where((r) => r['speaker'] == false).length;
      final hands = roster.where((r) => ((r['hand'] ?? 0) as num) > 0).length;
      void act(String a, String msg) {
        v.mod(a);
        v.toast(msg);
      }

      Widget sec(String t) => Padding(padding: const EdgeInsets.fromLTRB(2, 12, 2, 4), child: Text(t, style: TextStyle(color: n.mut, fontWeight: FontWeight.w700, fontSize: 12)));
      Widget sm(String label, String icon, int count, VoidCallback f) => Opacity(opacity: count == 0 ? .6 : 1, child: WebBtn(label, icon: icon, small: true, onTap: count == 0 ? null : f));
      return _menuCard(
        c,
        width: 380,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _qmH(c, 'Điều hành phòng họp', icon: 'gavel'),
          sec('Quyền trong phòng'),
          _toggleRow(c, cfg['lock'] == true, 'Khoá phòng', 'Người mới không vào được; người đang ở trong phòng vẫn ở lại', (x) => v.setCfg('lock', x)),
          _toggleRow(c, cfg['open'] == true, 'Ai vào cũng được nói', 'Bỏ chế độ nghe cho người vào sau; người đang nghe bấm "Cho tất cả phát biểu"', (x) => v.setCfg('open', x)),
          _toggleRow(c, cfg['noHands'] != true, 'Cho giơ tay', 'Tắt đi thì người nghe không xin phát biểu được, tay đang giơ được hạ hết', (x) => v.setCfg('noHands', !x)),
          _toggleRow(c, cfg['hostShare'] == true, 'Chỉ chủ trì chia sẻ màn hình', 'Màn hình người khác đang chia sẻ sẽ dừng', (x) => v.setCfg('hostShare', x), last: true),
          sec('Thao tác nhanh'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            sm('Tắt mic tất cả', 'micOff', 1, () => act('muteall', 'Đã tắt mic mọi người')),
            sm('Cho tất cả phát biểu${listen > 0 ? ' ($listen)' : ''}', 'mic', listen, () => act('allowall', 'Đã cho tất cả phát biểu')),
            sm('Hạ tất cả tay${hands > 0 ? ' ($hands)' : ''}', 'hand', hands, () => act('lowerall', 'Đã hạ tất cả tay')),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 12, 2, 0),
            child: Text('Chuột phải (hoặc nhấn giữ) vào một người để tắt mic, mời xuống hoặc mời ra khỏi phòng. Cài đặt này giữ tới khi phòng trống.', style: TextStyle(color: n.faint, fontSize: 12)),
          ),
        ]),
      );
    },
  ),
);

/// Menu một người (.umenu, chuột phải / nhấn giữ tại [at]): hồ sơ, nhắn tin, âm lượng và tắt tiếng riêng trên máy này, quyền chủ trì.
Future<void> showVoiceUserMenu(BuildContext context, Store store, Voice v, int uid, {Offset? at}) => _popNear<void>(
  context,
  at: at,
  (c) => ListenableBuilder(
    listenable: v,
    builder: (c, _) {
      final n = c.neo;
      final u = store.userById(uid);
      final me = uid == v.myId;
      final r = v.chId != null ? v.member(uid) : null;
      final inRoom = r != null && !me;
      final host = v.amHost && !me && r != null && r['host'] != true && v.isMeeting(v.chId);
      Widget sep() => Container(height: 1, color: n.line, margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 5));
      Widget item(String ic, String label, VoidCallback f, {bool danger = false, Widget? trail, bool close = true}) => Hover(
        builder: (h) => GestureDetector(
          onTap: () {
            if (close) Navigator.pop(c);
            f();
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(color: h ? n.card2 : null, borderRadius: BorderRadius.circular(8)),
            child: Row(spacing: 10, children: [
              NeoIcon(ic, size: 16, color: danger ? n.bad : n.tx),
              Expanded(child: Text(label, style: TextStyle(fontSize: 14, color: danger ? n.bad : n.tx))),
              ?trail,
            ]),
          ),
        ),
      );
      Widget slider(String k, String label) {
        final val = v.vol(k, uid);
        return Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(color: n.mut, fontSize: 13)),
            const SizedBox(height: 6),
            Row(spacing: 8, children: [
              Expanded(
                child: _range(c, val, (x) {
                  final fk = k == 'uvol' ? 'umute' : 'smute';
                  if (v.flag(fk, uid) && x > 0) v.setPref(fk, uid, false);
                  v.setVol(k, uid, x.round());
                }),
              ),
              SizedBox(width: 40, child: Text('$val%', textAlign: TextAlign.right, style: TextStyle(color: n.tx, fontWeight: FontWeight.w700, fontSize: 13, fontFeatures: const [FontFeature.tabularFigures()]))),
            ]),
          ]),
        );
      }

      Widget chk(String k, String label) {
        final on = v.flag(k, uid);
        return item(
          k == 'umute' ? 'volOff' : 'screen',
          label,
          () => v.setPref(k, uid, !on),
          close: false,
          trail: Container(
            width: 18,
            height: 18,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: on ? n.acc : null, borderRadius: BorderRadius.circular(5), border: Border.all(color: on ? n.acc : n.line, width: 2)),
            child: on ? const NeoIcon('check', size: 13, color: Colors.white) : null,
          ),
        );
      }

      return _menuCard(
        c,
        width: 252,
        radius: 12,
        padding: const EdgeInsets.all(6),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
            child: Row(spacing: 8, children: [
              Avatar(store, u, size: 28),
              Expanded(child: Text('${u.name}${me ? ' (bạn)' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700))),
            ]),
          ),
          item('user', 'Xem hồ sơ', () => showProfile(context, store, uid)),
          if (!me && !u.bot)
            item('chat', 'Nhắn tin', () async {
              await store.openDmWith(uid);
              store.go('chat');
              if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
            }),
          if (inRoom) ...[sep(), slider('uvol', 'Âm lượng giọng nói'), chk('umute', 'Tắt tiếng trên máy tôi')],
          if (inRoom && r['screen'] == true) ...[slider('svol', 'Âm lượng màn hình chia sẻ'), chk('smute', 'Tắt tiếng màn hình')],
          if (me && v.chId != null) ...[sep(), item('gear', 'Cài đặt giọng nói và video', () => showDialog(context: context, builder: (_) => _VoiceSettings(v)))],
          if (host) ...[
            sep(),
            Padding(padding: const EdgeInsets.fromLTRB(10, 4, 10, 2), child: Text('Chủ trì', style: TextStyle(color: n.mut, fontSize: 12, fontWeight: FontWeight.w700))),
            item('micOff', 'Tắt mic người này', () => v.mod('mute', uid)),
            r['speaker'] == false ? item('mic', 'Cho phát biểu', () => v.mod('allow', uid)) : item('hand', 'Mời về chế độ nghe', () => v.mod('revoke', uid)),
            item('logout', 'Mời ra khỏi phòng', () => v.mod('kick', uid), danger: true),
          ],
          if (inRoom) Padding(padding: const EdgeInsets.fromLTRB(10, 4, 10, 4), child: Text('Âm lượng và tắt tiếng chỉ áp dụng trên máy của bạn.', style: TextStyle(color: n.faint, fontSize: 12))),
        ]),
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
