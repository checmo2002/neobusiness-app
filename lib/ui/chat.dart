import 'dart:async';
import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../prefs.dart';
import '../voice.dart';
import 'voice.dart' show CallButtons, DmCallBar;
import '../store.dart';
import '../theme.dart';
import 'common.dart';
import 'drop.dart';
import 'icons.dart';
import 'profile.dart';

const _maxFile = 50 * 1048576; // máy chủ nhận tối đa 50 MB mỗi tệp
const _maxFiles = 10; // và tối đa 10 tệp một tin nhắn
const _hint = Color(0xFF757575); // màu chữ gợi ý mặc định của trình duyệt (web không đặt ::placeholder)
const _yellow = Color(0xFFF5C400); // tin nhắc tên mình (.msg.mentioned, .mention.me)

/// Bố cục điện thoại của web (≤760px).
bool _phone(BuildContext c) => MediaQuery.sizeOf(c).width <= 760;

/// Khung chat của cuộc trò chuyện đang mở (kênh hoặc tin nhắn riêng).
class ChatPane extends StatefulWidget {
  const ChatPane(this.store, {super.key, this.showBack = false, this.onMembers});
  final Store store;
  final bool showBack;

  /// Cửa sổ ≤ 1100px: nút thành viên (.mem-btn) ở đầu kênh mở ngăn kéo thành viên (home.dart lo).
  final VoidCallback? onMembers;
  @override
  State<ChatPane> createState() => _ChatPaneState();
}

class _ChatPaneState extends State<ChatPane> {
  static int? _pendingJump; // tin cần nhảy tới sau khi mở cuộc trò chuyện (bấm kết quả tìm / tin ghim)
  final _scroll = ScrollController();
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _keys = <int, GlobalKey>{}; // id tin -> khung của tin (để cuộn tới)
  bool _loadingOlder = false;
  final Set<String> _noMore = {};
  bool _sending = false;
  bool _ack = false; // "Bắt buộc đọc" cho tin sắp gửi (chỉ kênh công ty / phòng ban)
  bool _away = false; // đã cuộn lên xa tin mới nhất: hiện nút "Về tin mới nhất"
  int? _flash; // tin vừa nhảy tới, nháy nền
  Message? _replyTo;
  Message? _editing; // đang sửa tin của mình ngay trong khung soạn (như web)
  final List<PendingFile> _files = [];
  String? _mentionQuery; // đang gõ "@..." thì gợi ý người
  int _mi = 0; // gợi ý đang chọn (mũi tên lên / xuống)

  Store get s => widget.store;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _input.addListener(_onInput);
    SharedPreferences.getInstance().then(loadPrefs); // cỡ chữ có thể vừa đổi ở Cài đặt
    _focus.onKeyEvent = (node, e) => _key(e);
  }

  /// Phím trong khung soạn (giống bindComposer của web): Enter gửi / lưu, Shift+Enter xuống dòng,
  /// Esc bỏ trả lời / sửa, mũi tên lên khi khung trống thì sửa tin cuối của mình, Ctrl+V dán ảnh / tệp.
  KeyEventResult _key(KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final hw = HardwareKeyboard.instance;
    final sug = _suggestions();
    if (sug.isNotEmpty) {
      if (k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.arrowUp) {
        setState(() => _mi = (_mi + (k == LogicalKeyboardKey.arrowDown ? 1 : -1) + sug.length) % sug.length);
        return KeyEventResult.handled;
      }
      if ((k == LogicalKeyboardKey.enter && !hw.isShiftPressed) || k == LogicalKeyboardKey.tab) {
        _pickMention(sug[_mi.clamp(0, sug.length - 1)]);
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.escape) {
        setState(() => _mentionQuery = null);
        return KeyEventResult.handled;
      }
    }
    if (e is KeyRepeatEvent) return KeyEventResult.ignored;
    if (k == LogicalKeyboardKey.enter && !hw.isShiftPressed) {
      if (s.live) _send(); // mất kết nối: không gửi (dải "Mất kết nối" đang báo)
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape && (_replyTo != null || _editing != null)) {
      _cancelCompose();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp && _input.text.isEmpty && _editing == null) {
      final mine = s.messages[s.conv]?.where((m) => m.userId == s.myId && !m.deleted && m.sys == null).lastOrNull;
      if (mine != null) {
        _startEdit(mine);
        return KeyEventResult.handled;
      }
    }
    if (k == LogicalKeyboardKey.keyV && (hw.isControlPressed || hw.isMetaPressed) && !hw.isShiftPressed && desktopDrop && _editing == null) {
      _paste();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Ctrl+V: tệp đã chép thì đính kèm, có chữ thì dán chữ, chỉ có ảnh (ảnh chụp màn hình…) thì đính kèm ảnh.
  /// Chữ đứng trước ảnh: Word / Excel chép chữ kèm cả ảnh minh hoạ, người dùng muốn dán chữ.
  Future<void> _paste() async {
    final paths = await Pasteboard.files().catchError((_) => <String>[]);
    if (paths.isNotEmpty) return _addFiles([for (final p in paths) XFile(p)]);
    final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (t != null && t.isNotEmpty) {
      final v = _input.value;
      final sel = v.selection.isValid ? v.selection : TextSelection.collapsed(offset: v.text.length);
      _input.value = v.replaced(TextRange(start: sel.start, end: sel.end), t);
      return;
    }
    final img = await Pasteboard.image.catchError((_) => null); // máy không đọc được ảnh trong bộ nhớ tạm
    if (img == null || img.isEmpty) return;
    final at = DateTime.now().millisecondsSinceEpoch;
    await _addFiles([XFile.fromData(img, path: 'anh-dan-$at.png', mimeType: 'image/png', length: img.length)]); // XFile.fromData lấy tên từ path
  }

  void _startEdit(Message m) {
    setState(() {
      _editing = m;
      _replyTo = null;
      _mentionQuery = null;
    });
    _input.value = TextEditingValue(
      text: m.body,
      selection: TextSelection.collapsed(offset: m.body.length),
    );
    _focus.requestFocus();
  }

  void _cancelCompose() {
    if (_editing != null) _input.clear();
    setState(() {
      _editing = null;
      _replyTo = null;
    });
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onInput() {
    if (_input.text.isNotEmpty && _editing == null) s.sendTyping();
    final sel = _input.selection.baseOffset;
    final before = sel < 0 ? _input.text : _input.text.substring(0, sel);
    final m = RegExp(r'(^|\s)@([^\s@]{0,20})$').firstMatch(before);
    final q = s.conv?.startsWith('c:') == true && m != null ? m.group(2) : null;
    if (q != _mentionQuery) {
      setState(() {
        _mentionQuery = q;
        _mi = 0;
      });
    }
  }

  List<User> _suggestions() {
    final q = _mentionQuery;
    if (q == null) return const [];
    final f = foldVi(q);
    return s.users.values.where((u) => u.id != s.myId && !u.bot && (f.isEmpty || foldVi(u.name).split(' ').any((w) => w.startsWith(f)))).take(6).toList();
  }

  void _pickMention(User u) {
    final sel = _input.selection.baseOffset < 0 ? _input.text.length : _input.selection.baseOffset;
    final before = _input.text.substring(0, sel).replaceFirst(RegExp(r'@[^\s@]*$'), '@${u.name} ');
    final after = _input.text.substring(sel);
    _input.value = TextEditingValue(
      text: before + after,
      selection: TextSelection.collapsed(offset: before.length),
    );
    setState(() => _mentionQuery = null);
  }

  void _onScroll() {
    final away = _scroll.hasClients && _scroll.position.pixels > 600;
    if (away != _away) setState(() => _away = away);
    _maybeOlder();
  }

  // Danh sách đảo ngược (tin mới ở dưới): cuộn gần đỉnh thì tải tin cũ hơn.
  Future<void> _maybeOlder() async {
    final key = s.conv;
    if (key == null || _loadingOlder || _noMore.contains(key)) return;
    if (_scroll.position.pixels < _scroll.position.maxScrollExtent - 300) return;
    _loadingOlder = true;
    try {
      if (!await s.loadOlder(key)) _noMore.add(key);
    } catch (_) {
    } finally {
      _loadingOlder = false;
    }
  }

  /// Bấm trích dẫn trả lời (hoặc kết quả tìm): cuộn tới tin gốc và nháy nền (jumpTo của web).
  /// Tin chưa dựng thì cuộn dần lên; chưa tải thì tải thêm tin cũ.
  Future<void> _jump(int mid) async {
    final key = s.conv;
    for (var i = 0; i < 80 && mounted && s.conv == key; i++) {
      final ctx = _keys[mid]?.currentContext;
      if (ctx != null && ctx.mounted) {
        await Scrollable.ensureVisible(ctx, alignment: .4, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
        if (!mounted) return;
        setState(() => _flash = mid);
        Timer(const Duration(milliseconds: 1600), () {
          if (mounted && _flash == mid) setState(() => _flash = null);
        });
        return;
      }
      final list = s.messages[key] ?? const <Message>[];
      if (list.any((m) => m.id == mid)) {
        if (!_scroll.hasClients) return;
        final p = _scroll.position;
        _scroll.jumpTo((p.pixels + p.viewportDimension * .8).clamp(0, p.maxScrollExtent));
        await WidgetsBinding.instance.endOfFrame;
      } else if (key == null || _noMore.contains(key) || !await s.loadOlder(key).catchError((_) => false)) {
        if (key != null) _noMore.add(key);
        _toast('Không tìm thấy tin gốc');
        return;
      } else {
        await WidgetsBinding.instance.endOfFrame;
      }
    }
  }

  Future<void> _attach() async {
    final picked = await FilePicker.pickFiles();
    await _addFiles([for (final f in picked) f.xFile]);
  }

  /// Thêm tệp vào tin đang soạn (chọn, kéo thả, dán): tối đa 10 tệp, mỗi tệp 50 MB như web.
  Future<void> _addFiles(List<XFile> picked) async {
    if (_editing != null) return _toast('Đang sửa tin nhắn, không đính kèm thêm tệp được');
    for (final f in picked) {
      if (_files.length >= _maxFiles) {
        _toast('Tối đa $_maxFiles tệp một tin nhắn');
        break;
      }
      try {
        if (await f.length() > _maxFile) {
          _toast('"${f.name}" lớn hơn 50 MB');
          continue;
        }
        _files.add(PendingFile(f.name, await f.readAsBytes()));
      } catch (_) {
        _toast('Không đọc được "${f.name}"');
      }
    }
    if (mounted) setState(() {});
    _focus.requestFocus();
  }

  Future<void> _send() async {
    final t = _input.text;
    final ed = _editing;
    if (ed != null) {
      if (_sending) return;
      setState(() => _sending = true);
      try {
        if (t.trim() != ed.body) await s.edit(ed, t.trim());
        _input.clear();
        _editing = null;
      } on ApiError catch (e) {
        _toast(e.message);
      } finally {
        if (mounted) setState(() => _sending = false);
        _focus.requestFocus();
      }
      return;
    }
    if ((t.trim().isEmpty && _files.isEmpty) || _sending) return;
    setState(() => _sending = true);
    try {
      await s.send(t, files: List.of(_files), replyTo: _replyTo?.id, ack: _ack);
      _ack = false;
      _input.clear();
      _files.clear();
      _replyTo = null;
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } on ApiError catch (e) {
      _toast(e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
      _focus.requestFocus();
    }
  }

  void _toast(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _act(Message m, String what) async {
    try {
      switch (what) {
        case 'reply':
          setState(() {
            _replyTo = m;
            if (_editing != null) _input.clear();
            _editing = null;
          });
          _focus.requestFocus();
        case 'edit':
          _startEdit(m);
        case 'delete':
          final ok = await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
              title: const Text('Xoá tin nhắn?'),
              content: const Text('Tin nhắn và tệp đính kèm sẽ bị xoá với mọi người. Không khôi phục được.'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Thôi')),
                FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Xoá')),
              ],
            ),
          );
          if (ok == true) await s.delete(m);
        case 'pin':
          await s.pin(m);
        case 'copy':
          await Clipboard.setData(ClipboardData(text: m.body));
          _toast('Đã chép');
        default:
          if (what.startsWith('jump:')) return await _jump(int.parse(what.substring(5)));
          if (emojis.contains(what)) await s.react(m, what);
      }
    } on ApiError catch (e) {
      _toast(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return ListenableBuilder(
      listenable: Listenable.merge([s, msgFontSize]),
      builder: (context, _) {
        final key = s.conv;
        if (key == null) {
          return Center(
            child: Text('Chọn một kênh để bắt đầu', style: TextStyle(color: n.mut)),
          );
        }
        final ch = s.channelOf(key);
        final dm = s.dmOf(key);
        final list = s.messages[key];
        final canSend = dm?.canSend ?? ch?.j['readOnly'] != true; // kênh biên bản AI: chỉ Neox đăng
        final typingNow = s.typingIn(key);
        final sug = _suggestions();
        final fs = msgFontSize.value;
        final phone = _phone(context);
        final pend = _pendingJump;
        if (pend != null && list != null && list.isNotEmpty) {
          _pendingJump = null;
          WidgetsBinding.instance.addPostFrameCallback((_) => _jump(pend));
        }
        final mod = dm != null || ch == null || _canMod(s, ch);
        return DropZone(
          enabled: canSend,
          label: 'Thả tệp vào đây để gửi',
          onFiles: _addFiles,
          child: Column(
            children: [
              _Header(s, key, showBack: widget.showBack, onMembers: widget.onMembers),
              if (dm != null && Voice.current != null) DmCallBar(s, Voice.current!, dm.id),
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: list == null
                          ? Center(
                              child: Text('Đang tải tin nhắn…', style: TextStyle(color: n.mut, fontSize: 15)),
                            )
                          : list.isEmpty
                          ? _empty(n, dm)
                          : SelectionArea(
                              child: ListView.builder(
                                controller: _scroll,
                                reverse: true,
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                itemCount: list.length,
                                itemBuilder: (context, i) {
                                  final idx = list.length - 1 - i;
                                  final m = list[idx];
                                  final prev = idx > 0 ? list[idx - 1] : null;
                                  final newDay = prev == null || dayLabel(prev.at) != dayLabel(m.at);
                                  final head = newDay || prev.userId != m.userId || m.at.difference(prev.at).inMinutes >= 5 || prev.sys != null || m.reply != null;
                                  return Column(
                                    key: _keys.putIfAbsent(m.id, GlobalKey.new),
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      if (newDay) _DaySep(_dayLong(m.at)),
                                      if (m.sys == null && head && !newDay && prev.sys == null) const SizedBox(height: 12), // .msg+.msg:not(.cont)
                                      MessageTile(s, m, head: head, fontSize: fs, editing: _editing?.id == m.id, flash: _flash == m.id, mod: mod, onAct: (w) => _act(m, w)),
                                    ],
                                  );
                                },
                              ),
                            ),
                    ),
                    if (_away)
                      Positioned(
                        right: 16,
                        bottom: 10,
                        child: Hover(
                          builder: (h) => GestureDetector(
                            onTap: () => _scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut),
                            child: Container(
                              height: 32,
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              decoration: BoxDecoration(
                                color: h ? n.card2 : n.card,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: n.line),
                                boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 18, offset: Offset(0, 6))],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: 6,
                                children: [
                                  Transform.rotate(angle: -1.5708, child: NeoIcon('chevL', size: 14, color: n.tx)),
                                  Text(
                                    'Về tin mới nhất',
                                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: n.tx),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (sug.isNotEmpty) Positioned(left: phone ? 10 : 24, bottom: 0, child: _mentionPop(n, sug)),
                  ],
                ),
              ),
              Container(
                height: 18,
                padding: const EdgeInsets.fromLTRB(26, 4, 26, 0),
                alignment: Alignment.topLeft,
                child: typingNow.isEmpty
                    ? null
                    : Text(
                        dm != null ? '${dm.other['name']} đang nhập…' : '${typingNow.map((u) => u.name).join(', ')} đang nhập…',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: n.faint, fontSize: 12, height: 1.2),
                      ),
              ),
              if (!canSend)
                Padding(
                  padding: phone ? const EdgeInsets.fromLTRB(10, 8, 10, 10) : const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: n.card,
                      borderRadius: BorderRadius.circular(phone ? 14 : 12),
                      border: Border.all(color: n.line),
                    ),
                    child: Text(
                      dm == null
                          ? 'Chỉ trợ lý AI đăng trong kênh này. Bạn vẫn đọc và thả cảm xúc được.'
                          : dm.bot
                          ? 'Neox chỉ gửi nhắc việc, không nhận tin nhắn. Cần lùi hạn hay hỏi thêm thì nhắn người giao việc.'
                          : 'Hai người không còn cùng công ty nên không nhắn tiếp được. Bạn vẫn đọc được tin cũ.',
                      style: TextStyle(color: n.mut, fontSize: 14),
                    ),
                  ),
                )
              else
                _composer(n, ch, dm, phone),
            ],
          ),
        );
      },
    );
  }

  /// Chưa có tin (drawConv của web): kênh một dòng mời mở lời; tin nhắn riêng ảnh + tên người kia.
  Widget _empty(Neo n, DmThread? dm) {
    if (dm == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(40),
          child: Text(
            'Chưa có tin nhắn nào. Hãy là người mở lời!',
            textAlign: TextAlign.center,
            style: TextStyle(color: n.mut, fontSize: 15),
          ),
        ),
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Avatar(s, s.userById(dm.otherId), size: 72),
            const SizedBox(height: 12),
            Text('${dm.other['name']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const SizedBox(height: 4),
            Text(
              'Đây là đầu cuộc trò chuyện riêng của hai bạn.',
              textAlign: TextAlign.center,
              style: TextStyle(color: n.mut, fontSize: 15),
            ),
          ],
        ),
      ),
    );
  }

  /// Gợi ý @nhắc tên (.mpop của web).
  Widget _mentionPop(Neo n, List<User> sug) => Container(
    width: 320,
    constraints: const BoxConstraints(maxHeight: 280),
    padding: const EdgeInsets.all(6),
    decoration: BoxDecoration(
      color: n.card,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: n.line),
      boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 34, offset: Offset(0, 12))],
    ),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
            child: Text(
              'NHẮC TÊN TRONG KÊNH',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .55, color: n.faint),
            ),
          ),
          for (final (i, u) in sug.indexed)
            Hover(
              builder: (h) => GestureDetector(
                onTap: () {
                  _pickMention(u);
                  _focus.requestFocus();
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  decoration: BoxDecoration(color: i == _mi || h ? n.card2 : null, borderRadius: BorderRadius.circular(8)),
                  child: Row(
                    spacing: 8,
                    children: [
                      Avatar(s, u, size: 24, online: s.online.contains(u.id)),
                      Flexible(
                        child: Text(
                          u.name,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                        ),
                      ),
                      RoleIcon(u.position, size: 14),
                      const Spacer(),
                      Text(_deptName(s, u.deptId), style: TextStyle(fontSize: 11, color: n.faint)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _composer(Neo n, Channel? ch, DmThread? dm, bool phone) {
    final ed = _editing;
    final side = phone ? 10.0 : 24.0;
    final bar = ed != null || _replyTo != null;
    final ackable = ed == null && ch != null && ch.teamId == null && s.me['canAck'] == true;
    final narrow = MediaQuery.sizeOf(context).width <= 1100;
    final b = const TextStyle(fontWeight: FontWeight.w700).copyWith(color: n.tx);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (bar)
          Container(
            margin: EdgeInsets.symmetric(horizontal: side),
            padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
            decoration: BoxDecoration(
              color: n.card2,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
            ),
            child: Row(
              spacing: 8,
              children: [
                NeoIcon(ed != null ? 'edit' : 'reply', size: 15, color: n.mut),
                Expanded(
                  child: Text.rich(
                    ed != null
                        ? TextSpan(
                            children: [
                              const TextSpan(text: 'Đang sửa tin nhắn · '),
                              TextSpan(text: 'Enter', style: b),
                              const TextSpan(text: ' để lưu, '),
                              TextSpan(text: 'Esc', style: b),
                              const TextSpan(text: ' để huỷ'),
                            ],
                          )
                        : TextSpan(
                            children: [
                              const TextSpan(text: 'Đang trả lời '),
                              TextSpan(text: s.userById(_replyTo!.userId).name, style: b),
                              TextSpan(text: ': ${(_replyTo!.body.isEmpty ? '[Tệp đính kèm]' : _replyTo!.body).characters.take(90)}'),
                            ],
                          ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: n.mut, fontSize: 13),
                  ),
                ),
                IconBox('x', tip: ed != null ? 'Huỷ sửa' : 'Bỏ trả lời', size: 24, iconSize: 14, onTap: _cancelCompose),
              ],
            ),
          ),
        if (_files.isNotEmpty)
          Container(
            margin: EdgeInsets.symmetric(horizontal: side),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: n.card2,
              borderRadius: BorderRadius.vertical(top: Radius.circular(bar ? 0 : 12)),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(spacing: 8, children: [for (final f in _files) _pendCard(n, f)]),
            ),
          ),
        Padding(
          padding: phone ? const EdgeInsets.fromLTRB(10, 8, 10, 10) : const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Container(
            padding: phone ? const EdgeInsets.fromLTRB(14, 8, 8, 8) : const EdgeInsets.all(4).copyWith(left: 8),
            decoration: BoxDecoration(
              color: n.card,
              borderRadius: BorderRadius.circular(phone ? 14 : 12),
              border: Border.all(color: n.line),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              spacing: phone ? 10 : 6,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 2, bottom: 2),
                  child: IconBox('clip', tip: desktopDrop ? 'Đính kèm tệp · có thể kéo thả hoặc dán ảnh' : 'Đính kèm tệp', iconSize: 20, onTap: _sending || ed != null ? null : _attach),
                ),
                Expanded(
                  child: TextField(
                    controller: _input,
                    focusNode: _focus,
                    minLines: 1,
                    maxLines: 6,
                    maxLength: 4000,
                    buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    style: TextStyle(fontSize: 15, height: 1.5, color: n.tx),
                    cursorColor: n.tx,
                    decoration: InputDecoration(
                      hintText: dm != null ? 'Nhắn riêng cho ${dm.other['name']}' : 'Nhắn #${ch?.name ?? ''}',
                      hintStyle: const TextStyle(color: _hint, fontSize: 15, height: 1.5),
                      filled: false,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 8),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
                  ),
                ),
                if (ackable)
                  Tooltip(
                    message: 'Yêu cầu mọi người bấm Đã đọc',
                    child: Semantics(
                      button: true,
                      toggled: _ack,
                      label: 'Bắt buộc đọc',
                      child: Hover(
                        builder: (h) => GestureDetector(
                          onTap: () => setState(() => _ack = !_ack),
                          child: Container(
                            height: 32,
                            width: narrow ? 32 : null,
                            margin: const EdgeInsets.only(bottom: 2),
                            padding: narrow ? null : const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(color: _ack ? n.warn.withValues(alpha: .20) : (h ? n.card2 : null), borderRadius: BorderRadius.circular(10)),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              spacing: 5,
                              children: [
                                NeoIcon('check', size: 18, color: _ack ? n.warn : (h ? n.tx : n.mut)),
                                if (!narrow)
                                  Text(
                                    'Bắt buộc đọc',
                                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: _ack ? n.warn : (h ? n.tx : n.mut)),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                Tooltip(
                  message: !s.live ? 'Mất kết nối, chưa gửi được' : (ed != null ? 'Lưu' : 'Gửi'),
                  child: Semantics(
                    button: true,
                    enabled: s.live,
                    label: ed != null ? 'Lưu' : 'Gửi',
                    child: GestureDetector(
                      onTap: _sending || !s.live ? null : _send,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: Container(
                          width: phone ? 40 : 36,
                          height: phone ? 40 : 36,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: s.live ? n.acc : n.neut, borderRadius: BorderRadius.circular(10)),
                          child: _sending
                              ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : NeoIcon(ed != null ? 'check' : 'send', size: 18, color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Tệp chờ gửi (.pf của web).
  Widget _pendCard(Neo n, PendingFile f) {
    final ext = f.name.contains('.') ? f.name.split('.').last.characters.take(4).toString().toUpperCase() : '';
    return Container(
      width: 200,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: n.card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: n.line),
      ),
      child: Row(
        spacing: 8,
        children: [
          _isImage(f.name)
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(7),
                  child: Image.memory(f.bytes, width: 40, height: 40, fit: BoxFit.cover, errorBuilder: (_, _, _) => _Fk(ext, const Color(0xFF64748B), small: true)),
                )
              : _Fk(ext, const Color(0xFF64748B), small: true),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  f.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                Text(_fmtSize(f.bytes.length), style: TextStyle(fontSize: 11, color: n.mut)),
              ],
            ),
          ),
          IconBox('x', tip: 'Bỏ tệp này', size: 24, iconSize: 14, onTap: () => setState(() => _files.remove(f))),
        ],
      ),
    );
  }
}

bool _isImage(String name) => RegExp(r'\.(png|jpe?g|gif|webp)$', caseSensitive: false).hasMatch(name);

String _fmtSize(num n) => n < 1024
    ? '$n B'
    : n < 1048576
    ? '${(n / 1024).round()} KB'
    : '${(n / 1048576).toStringAsFixed(1)} MB';

String _deptName(Store s, int? id) => (s.departments.where((d) => d['id'] == id).firstOrNull?['name'] ?? '') as String;

/// canModCh của web: quản trị, Ban lãnh đạo, trưởng / phó phòng của kênh phòng mình; nhóm riêng thì chủ nhóm.
bool _canMod(Store s, Channel ch) {
  if (ch.teamId != null) return ((s.boot['teams'] ?? []) as List).where((t) => t['id'] == ch.teamId).firstOrNull?['role'] == 'owner';
  final myDept = s.me['deptId'];
  final lead = s.departments.where((d) => d['id'] == myDept).firstOrNull?['kind'] == 'leadership';
  return s.me['isAdmin'] == true || lead || (ch.deptId != null && ch.deptId == myDept && ['truong_phong', 'pho_phong'].contains(s.me['position']));
}

/// Nhãn ngày của web: Hôm nay / Hôm qua / "thứ sáu, 05/12/2026".
String _dayLong(DateTime t) {
  final d = dayLabel(t);
  if (d == 'Hôm nay' || d == 'Hôm qua') return d;
  const wd = ['thứ hai', 'thứ ba', 'thứ tư', 'thứ năm', 'thứ sáu', 'thứ bảy', 'chủ nhật'];
  String two(int x) => x.toString().padLeft(2, '0');
  return '${wd[t.weekday - 1]}, ${two(t.day)}/${two(t.month)}/${t.year}';
}

class _Header extends StatelessWidget {
  const _Header(this.s, this.convKey, {required this.showBack, this.onMembers});
  final Store s;
  final String convKey;
  final bool showBack;
  final VoidCallback? onMembers;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final ch = s.channelOf(convKey);
    final dm = s.dmOf(convKey);
    final phone = _phone(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final flat = ch != null && !phone; // .ch-top: một dòng, nút phẳng 32px
    Widget btn(String icon, String tip, VoidCallback onTap) => IconBox(icon, tip: tip, onTap: onTap, boxed: !flat, size: flat ? 32 : 40, iconSize: 18, color: flat ? null : n.tx);
    final buttons = <Widget>[
      if (dm != null && Voice.current != null) CallButtons(s, Voice.current!, dm.id),
      if (ch != null && onMembers != null) btn('users', 'Thành viên', onMembers!),
      btn('thumbtack', 'Tin đã ghim', () => _pins(context)),
      btn('search', 'Tìm tin nhắn (Ctrl+K)', () => openMessageSearch(context, s)),
      btn(dark ? 'sun' : 'moon', 'Đổi chế độ sáng / tối', () => s.toggleTheme(dark)),
    ];
    final back = showBack
        ? Padding(
            padding: const EdgeInsets.only(right: 10),
            child: IconBox('chevL', tip: 'Quay lại', onTap: () => Navigator.of(context).maybePop(), size: 40, iconSize: 20, boxed: true, radius: 12, color: n.tx),
          )
        : null;
    if (flat) {
      final scope = ch.deptId == null ? 'Toàn công ty' : 'Chỉ ${_deptName(s, ch.deptId)}';
      return Container(
        height: 49,
        padding: EdgeInsets.only(left: showBack ? 8 : 20, right: 10),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: n.line)),
        ),
        child: Row(
          children: [
            ?back,
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * (ch.deptId != null ? .4 : .3)),
              child: Text.rich(
                TextSpan(
                  children: [
                    // kênh của phòng: ghi kèm tên phòng (hai phòng có thể cùng có #chung)
                    if (ch.deptId != null)
                      TextSpan(
                        text: '${_deptName(s, ch.deptId)} › ',
                        style: TextStyle(color: n.mut, fontWeight: FontWeight.w600),
                      ),
                    TextSpan(
                      text: '# ',
                      style: TextStyle(color: n.faint),
                    ),
                    TextSpan(text: ch.name),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Container(
                padding: const EdgeInsets.only(left: 12),
                decoration: BoxDecoration(
                  border: Border(left: BorderSide(color: n.line)),
                ),
                child: Text(
                  [ch.topic, scope].where((x) => x.isNotEmpty).join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: n.mut, fontSize: 13, height: 1.5),
                ),
              ),
            ),
            ...[for (final b in buttons) Padding(padding: const EdgeInsets.only(left: 2), child: b)],
          ],
        ),
      );
    }
    // .top: kênh trên điện thoại hoặc tin nhắn riêng
    final u = dm != null ? s.userById(dm.otherId) : null;
    final on = dm != null && s.online.contains(dm.otherId);
    final sub = dm != null
        ? [
            if (s.users.containsKey(dm.otherId)) ...[positions[u!.position] ?? '', _deptName(s, u.deptId)] else ((dm.other['companies'] as List?)?.join(', ') ?? ''),
            on ? 'Đang trực tuyến' : 'Ngoại tuyến',
          ].where((x) => x.isNotEmpty).join(' · ')
        : [ch?.topic ?? '', ch?.deptId == null ? 'Toàn công ty' : 'Chỉ ${_deptName(s, ch?.deptId)}'].where((x) => x.isNotEmpty).join(' · ');
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (dm != null)
          Row(
            spacing: 4,
            children: [
              Flexible(
                child: Text(
                  '${dm.other['name']}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: phone ? 17 : 18, fontWeight: FontWeight.w700, height: 1.22),
                ),
              ),
              RoleIcon(u?.position ?? '', size: 16),
            ],
          )
        else
          Text.rich(
            TextSpan(
              children: [
                if (ch?.deptId != null)
                  TextSpan(
                    text: '${_deptName(s, ch?.deptId)} › ',
                    style: TextStyle(color: n.mut, fontWeight: FontWeight.w600),
                  ),
                TextSpan(
                  text: '# ',
                  style: TextStyle(color: n.faint),
                ),
                TextSpan(text: ch?.name ?? ''),
              ],
            ),
            maxLines: 1, // tên kênh không gãy giữa chữ ("toàn-công- / ty"); dài thì "…"
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: phone ? 17 : 18, fontWeight: FontWeight.w700, height: 1.22),
          ),
        const SizedBox(height: 2),
        Text(
          sub,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: n.mut, fontSize: 13, height: 1.25),
        ),
      ],
    );
    return Container(
      constraints: BoxConstraints(minHeight: phone ? 64 : 0),
      padding: phone ? const EdgeInsets.fromLTRB(8, 12, 12, 12) : const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: n.line)),
      ),
      child: Row(
        children: [
          if (back != null) back else if (phone) const SizedBox(width: 50),
          if (dm != null) ...[
            Builder(
              builder: (c) => GestureDetector(
                onTap: () => showProfile(c, s, dm.otherId),
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Avatar(s, s.userById(dm.otherId), size: 34, online: on),
                ),
              ),
            ),
            SizedBox(width: phone ? 6 : 12),
          ],
          Expanded(child: title),
          ...[
            for (final b in buttons)
              Padding(
                padding: EdgeInsets.only(left: phone ? 6 : 12),
                child: b,
              ),
          ],
        ],
      ),
    );
  }

  Future<void> _pins(BuildContext context) async {
    final (k, id) = Store.parse(convKey);
    List<Message> list;
    try {
      final r = await s.api.get('/api/pins/$k/$id') as Map;
      list = (r['messages'] as List).map((m) => Message((m as Map).cast<String, dynamic>())).toList();
    } on ApiError catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      return;
    }
    if (!context.mounted) return;
    final n = context.neo;
    _modal(
      context,
      'thumbtack',
      'Tin đã ghim',
      list.isEmpty
          ? Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text('Chưa có tin nào được ghim.', style: TextStyle(color: n.mut)),
            )
          : Flexible(
              child: ListView(shrinkWrap: true, padding: const EdgeInsets.only(top: 10), children: [for (final m in list) _ResultRow(s, m, _fullTime(m.at))]),
            ),
    );
  }
}

String _fullTime(DateTime t) => fmtWhen(t);

/// Hộp thoại kiểu modalShell của web: thẻ rộng 620, cách đỉnh 12%, tiêu đề có biểu tượng, nút ✕.
Future<void> _modal(BuildContext context, String icon, String title, Widget body) => showDialog(context: context, barrierColor: const Color(0x8C000000), builder: (_) => _ModalCard(icon, title, body));

class _ModalCard extends StatelessWidget {
  const _ModalCard(this.icon, this.title, this.body);
  final String icon, title;
  final Widget body;
  @override
  Widget build(BuildContext c) {
    final n = c.neo;
    final size = MediaQuery.sizeOf(c);
    final phone = size.width <= 760;
    return Align(
      alignment: phone ? Alignment.bottomCenter : Alignment.topCenter,
      child: Padding(
        padding: phone ? const EdgeInsets.all(8) : EdgeInsets.fromLTRB(16, size.height * .12, 16, 16),
        child: Material(
          color: n.card,
          shape: RoundedRectangleBorder(
            borderRadius: phone ? const BorderRadius.vertical(top: Radius.circular(18), bottom: Radius.circular(12)) : BorderRadius.circular(16),
            side: BorderSide(color: n.line),
          ),
          child: Container(
            width: phone ? double.infinity : 620,
            constraints: BoxConstraints(maxHeight: size.height * (phone ? .92 : .84)),
            padding: EdgeInsets.all(phone ? 16 : 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  spacing: 8,
                  children: [
                    NeoIcon(icon, size: 18, color: n.tx),
                    Expanded(
                      child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    ),
                    IconBox('x', tip: 'Đóng', onTap: () => Navigator.pop(c)),
                  ],
                ),
                body,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Mở hộp "Tìm tin nhắn" (Ctrl+K của web).
Future<void> openMessageSearch(BuildContext context, Store s) => showDialog(context: context, barrierColor: const Color(0x8C000000), builder: (_) => SearchDialog(s));

/// Tìm tin nhắn trong các kênh mình xem được và tin nhắn riêng của mình (gõ không dấu cũng tìm được).
class SearchDialog extends StatefulWidget {
  const SearchDialog(this.s, {super.key});
  final Store s;
  @override
  State<SearchDialog> createState() => _SearchDialogState();
}

class _SearchDialogState extends State<SearchDialog> {
  List<Message>? _ch, _dm;
  Timer? _t;
  bool _focus = false;

  void _changed(String q) {
    _t?.cancel();
    _t = Timer(const Duration(milliseconds: 250), () => _go(q.trim()));
  }

  String _q = '';

  Future<void> _go(String q) async {
    _q = q;
    if (q.length < 2) {
      if (mounted) setState(() => _ch = _dm = null);
      return;
    }
    try {
      final r = await widget.s.api.get('/api/search?q=${Uri.encodeQueryComponent(q)}') as Map;
      List<Message> of(String k) => (r[k] as List).map((m) => Message((m as Map).cast<String, dynamic>())).toList();
      _ch = of('channel');
      _dm = of('dm');
    } catch (_) {
      _ch = _dm = [];
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final s = widget.s;
    Widget subH(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 6),
      child: Text(
        t.toUpperCase(),
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .66, color: n.faint),
      ),
    );
    String d(DateTime t) => dayMonth(t);
    String where(Message m) {
      if (m.kind == 'c') {
        final c = s.channelOf(m.conv);
        return '#${c?.name ?? ''}${c?.deptId != null ? ' · ${_deptName(s, c!.deptId)}' : ''}';
      }
      return 'với ${s.dmOf(m.conv)?.other['name'] ?? ''}';
    }

    final ch = _ch, dm = _dm;
    return _ModalCard(
      'search',
      'Tìm tin nhắn',
      Flexible(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 12),
            Focus(
              onFocusChange: (f) => setState(() => _focus = f),
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: n.bg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _focus ? n.acc : n.line),
                ),
                child: Row(
                  spacing: 8,
                  children: [
                    NeoIcon('search', size: 18, color: n.faint),
                    Expanded(
                      child: TextField(
                        autofocus: true,
                        onChanged: _changed,
                        style: TextStyle(fontSize: 15, color: n.tx),
                        decoration: const InputDecoration(
                          hintText: 'Gõ từ cần tìm (không cần dấu)…',
                          hintStyle: TextStyle(color: _hint, fontSize: 15),
                          filled: false,
                          isDense: true,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.only(top: 10),
                children: [
                  if (ch == null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(2, 2, 2, 12),
                      child: Text('Tìm trong các kênh bạn xem được của ${s.company['name'] ?? ''} và tin nhắn riêng của bạn.', style: TextStyle(color: n.mut)),
                    )
                  else if (ch.isEmpty && (dm ?? []).isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(2, 2, 2, 12),
                      child: Text('Không tìm thấy tin nào.', style: TextStyle(color: n.mut)),
                    )
                  else ...[
                    if (ch.isNotEmpty) ...[subH('Trong kênh · ${ch.length}'), for (final m in ch) _ResultRow(s, m, '${where(m)} · ${d(m.at)}', query: _q)],
                    if ((dm ?? []).isNotEmpty) ...[subH('Tin nhắn riêng · ${dm!.length}'), for (final m in dm) _ResultRow(s, m, '${where(m)} · ${d(m.at)}', query: _q)],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Một dòng kết quả tìm / tin ghim (.sres): bấm là mở cuộc trò chuyện và nhảy tới tin.
class _ResultRow extends StatelessWidget {
  const _ResultRow(this.s, this.m, this.small, {this.query = ''});
  final Store s;
  final Message m;
  final String small;
  final String query; // từ đang tìm: tô vàng trong nội dung (<mark> của web)

  /// Tô các từ tìm (không dấu, không phân biệt hoa thường) trong [text].
  List<TextSpan> _marked(String text) {
    final folded = foldVi(text); // foldVi giữ nguyên độ dài nên vị trí khớp với chữ gốc
    if (folded.length != text.length || query.trim().isEmpty) return [TextSpan(text: text)];
    final hits = List.filled(text.length, false);
    for (final w in foldVi(query).split(RegExp(r'\s+')).where((w) => w.isNotEmpty)) {
      for (var i = folded.indexOf(w); i >= 0; i = folded.indexOf(w, i + w.length)) {
        hits.fillRange(i, i + w.length, true);
      }
    }
    final out = <TextSpan>[];
    var i = 0;
    while (i < text.length) {
      var j = i;
      while (j < text.length && hits[j] == hits[i]) {
        j++;
      }
      out.add(
        TextSpan(
          text: text.substring(i, j),
          style: hits[i] ? TextStyle(backgroundColor: _yellow.withValues(alpha: .45)) : null,
        ),
      );
      i = j;
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final u = s.userById(m.userId);
    return Hover(
      builder: (h) => GestureDetector(
        onTap: () {
          Navigator.pop(context);
          _ChatPaneState._pendingJump = m.id;
          s.go('chat');
          s.open(m.conv);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          decoration: BoxDecoration(color: h ? n.card2 : null, borderRadius: BorderRadius.circular(10)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              Avatar(s, u, size: 30),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 1,
                  children: [
                    Text(u.name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                    Text(small, style: TextStyle(fontSize: 12, color: n.faint)),
                    Text.rich(
                      TextSpan(children: _marked(m.body.isEmpty ? '[Tệp đính kèm]' : m.body.replaceAll(RegExp(r'\s+'), ' '))),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, color: n.mut),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DaySep extends StatelessWidget {
  const _DaySep(this.label);
  final String label;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final side = _phone(context) ? 12.0 : 24.0;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: side, vertical: 10),
      child: Row(
        spacing: 12,
        children: [
          Expanded(child: Container(height: 1, color: n.line)),
          Text(label, style: TextStyle(color: n.faint, fontSize: 12)),
          Expanded(child: Container(height: 1, color: n.line)),
        ],
      ),
    );
  }
}

/// Một tin nhắn (.msg của web). Máy tính: rê chuột hiện thanh thao tác. Điện thoại: nhấn giữ mở bảng thao tác.
class MessageTile extends StatefulWidget {
  const MessageTile(this.store, this.m, {super.key, required this.head, required this.onAct, this.fontSize = 15, this.editing = false, this.flash = false, this.mod = true});
  final Store store;
  final Message m;
  final bool head;
  final double fontSize; // cỡ chữ tin nhắn trong Cài đặt (--msg-fs của web)
  final bool editing; // tin đang được sửa trong khung soạn
  final bool flash; // vừa nhảy tới tin này
  final bool mod; // được ghim / xoá tin người khác (canModCh của web)
  final void Function(String what) onAct;
  @override
  State<MessageTile> createState() => _MessageTileState();
}

class _MessageTileState extends State<MessageTile> {
  bool _hover = false, _hoverTools = false;
  final _tools = OverlayPortalController();
  final _link = LayerLink();
  final _taps = <String, TapGestureRecognizer>{}; // bấm link / @tên trong tin

  @override
  void dispose() {
    for (final r in _taps.values) {
      r.dispose();
    }
    super.dispose();
  }

  TapGestureRecognizer _tap(String key, VoidCallback f) => _taps.putIfAbsent(key, () => TapGestureRecognizer())..onTap = f;

  Store get store => widget.store;
  Message get m => widget.m;
  bool get mine => m.userId == store.myId;

  void _setHover({bool? msg, bool? tools}) {
    _hover = msg ?? _hover;
    _hoverTools = tools ?? _hoverTools;
    final show = (_hover || _hoverTools) && !m.deleted && desktopDrop;
    if (show != _tools.isShowing) show ? _tools.show() : _tools.hide();
    if (mounted) setState(() {});
  }

  /// Thao tác của tin (theo mtools của web; điện thoại thêm "Chép chữ").
  List<(String, String, String)> _actions({bool sheet = false}) => [
    ('reply', 'reply', 'Trả lời'),
    if (sheet && m.body.isNotEmpty) ('copy', 'copy', 'Chép chữ'),
    if (mine && !m.deleted) ('edit', 'edit', 'Sửa'),
    if (m.kind == 'c' && widget.mod) ('pin', 'thumbtack', m.pinned ? 'Bỏ ghim' : 'Ghim'),
    if (mine || (m.kind == 'c' && widget.mod)) ('delete', 'trash', 'Xoá'),
  ];

  Future<void> _sheet() async {
    final n = context.neo;
    final w = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: n.card,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final e in emojis)
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => Navigator.pop(c, e),
                      child: SizedBox.square(
                        dimension: 36,
                        child: Center(child: Text(e, style: const TextStyle(fontSize: 20))),
                      ),
                    ),
                ],
              ),
            ),
            Divider(color: n.line),
            for (final a in _actions(sheet: true))
              ListTile(
                leading: NeoIcon(a.$2, size: 20, color: a.$1 == 'delete' ? n.bad : n.mut),
                title: Text(a.$3, style: TextStyle(color: a.$1 == 'delete' ? n.bad : null)),
                onTap: () => Navigator.pop(c, a.$1),
              ),
          ],
        ),
      ),
    );
    if (w != null) widget.onAct(w);
  }

  /// Bảng 8 cảm xúc cạnh nút mặt cười (emojipop của web).
  Future<void> _emojiMore(BuildContext anchor) async {
    final box = anchor.findRenderObject() as RenderBox;
    final r = box.localToGlobal(Offset.zero) & box.size;
    final n = context.neo;
    final e = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Đóng',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 150),
      transitionBuilder: (_, a, _, child) => FadeTransition(
        opacity: a,
        child: ScaleTransition(scale: Tween(begin: .92, end: 1.0).animate(a), child: child),
      ),
      pageBuilder: (c, _, _) => CustomSingleChildLayout(
        delegate: _Above(r),
        child: Material(
          color: n.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: n.line),
          ),
          elevation: 8,
          shadowColor: Colors.black54,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 2,
              children: [
                for (final x in emojis)
                  Hover(
                    builder: (h) => GestureDetector(
                      onTap: () => Navigator.pop(c, x),
                      child: Container(
                        width: 36,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: h ? n.card2 : null, borderRadius: BorderRadius.circular(8)),
                        child: AnimatedScale(
                          scale: h ? 1.15 : 1,
                          duration: const Duration(milliseconds: 100),
                          child: Text(x, style: const TextStyle(fontSize: 20)),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (e != null) widget.onAct(e);
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final phone = _phone(context);
    if (m.sys != null) {
      final emergency = m.sys!.startsWith('emergency');
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 8),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: m.sys == 'emergency' ? n.bad.withValues(alpha: .12) : n.tx.withValues(alpha: .04),
          borderRadius: BorderRadius.circular(10),
          border: m.sys == 'emergency' ? Border(left: BorderSide(color: n.bad, width: 3)) : null,
        ),
        child: Row(
          spacing: 8,
          children: [
            NeoIcon(
              emergency
                  ? 'alert'
                  : m.sys == 'leave'
                  ? 'logout'
                  : 'plus',
              size: 15,
              color: m.sys == 'emergency' ? n.bad : (m.sys == 'emergency-end' ? n.good : n.mut),
            ),
            Expanded(
              child: Text(m.body, style: TextStyle(color: m.sys == 'emergency' ? n.tx : n.mut, fontSize: 13)),
            ),
            Text(hhmm(m.at), style: TextStyle(color: n.faint, fontSize: 11)),
          ],
        ),
      );
    }
    final u = store.userById(m.userId);
    final mentioned = m.mentions.contains(store.myId);
    final rx = m.reactions;
    final files = m.files;
    final imgs = files.where((f) => f['image'] == true).toList();
    final docs = files.where((f) => f['image'] != true).toList();
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (m.reply != null && widget.head) _ReplyLine(store, m.reply!, onTap: () => widget.onAct('jump:${m.reply!['id']}')),
        if (widget.head)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Builder(
                builder: (c) => GestureDetector(
                  onTap: () => showProfile(c, store, u.id),
                  child: Hover(
                    builder: (h) => Text(
                      u.name,
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, height: 1.35, decoration: h ? TextDecoration.underline : null),
                    ),
                  ),
                ),
              ),
              if (u.bot) const AiTag() else if (roleStyles.containsKey(u.position)) RoleIcon(u.position),
              Text(hhmm(m.at), style: TextStyle(color: n.faint, fontSize: 12)),
              if (m.pinned)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 3,
                  children: [
                    NeoIcon('thumbtack', size: 12, color: n.acct),
                    Text('đã ghim', style: TextStyle(fontSize: 11, color: n.acct)),
                  ],
                ),
            ],
          ),
        if (m.deleted)
          Row(
            spacing: 6,
            children: [
              NeoIcon('trash', size: 13, color: n.faint),
              Text(
                'Tin nhắn đã bị xoá',
                style: TextStyle(color: n.faint, fontStyle: FontStyle.italic, fontSize: widget.fontSize, height: 1.55),
              ),
            ],
          )
        else ...[
          if (m.body.isNotEmpty)
            Text.rich(
              TextSpan(
                children: [
                  ...store.userById(m.userId).bot ? _md(m.body, n) : _spans(m.body, n),
                  if (m.edited)
                    TextSpan(
                      text: '  (đã sửa)',
                      style: TextStyle(color: n.faint, fontSize: 11),
                    ),
                ],
              ),
              style: TextStyle(height: 1.55, fontSize: widget.fontSize, color: n.tx.withValues(alpha: .9)),
            ),
          if (imgs.isNotEmpty) _Images(store, imgs),
          for (final f in docs) FileView(store, f),
          if (m.j['ack'] is Map) _ackBar(n, m.j['ack'] as Map),
          if (rx.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final e in rx.entries)
                    _RxChip(
                      key: ValueKey(e.key),
                      emoji: e.key,
                      count: e.value.length,
                      mine: e.value.contains(store.myId),
                      who: e.value.map((id) => store.userById(id).name).join(', '),
                      onTap: () => widget.onAct(e.key),
                    ),
                ],
              ),
            ),
        ],
      ],
    );
    final hl = widget.flash
        ? n.acc.withValues(alpha: .22)
        : widget.editing
        ? n.acc.withValues(alpha: .08)
        : mentioned
        ? _yellow.withValues(alpha: .09)
        : (_hover || _hoverTools ? n.tx.withValues(alpha: .035) : null);
    final bar = m.pinned ? n.acc : (mentioned ? _yellow : null);
    final side = phone ? 12.0 : 24.0;
    return OverlayPortal(
      controller: _tools,
      overlayChildBuilder: (_) => Positioned(
        left: 0,
        top: 0,
        child: CompositedTransformFollower(
          link: _link,
          targetAnchor: Alignment.topRight,
          followerAnchor: Alignment.topRight,
          offset: Offset(phone ? -8 : -20, -14),
          child: MouseRegion(onEnter: (_) => _setHover(tools: true), onExit: (_) => _setHover(tools: false), child: _toolbar(n)),
        ),
      ),
      child: CompositedTransformTarget(
        link: _link,
        child: MouseRegion(
          onEnter: (_) => _setHover(msg: true),
          onExit: (_) => _setHover(msg: false),
          child: GestureDetector(
            onLongPress: m.deleted ? null : _sheet,
            child: AnimatedContainer(
              duration: Duration(milliseconds: widget.flash ? 0 : 900),
              decoration: BoxDecoration(
                color: hl,
                border: bar != null ? Border(left: BorderSide(color: bar, width: 3)) : null,
              ),
              padding: EdgeInsets.fromLTRB((phone ? 12 : 20) - (bar != null ? 3 : 0), widget.head ? 3 : 0, side, 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 40,
                    child: widget.head
                        ? Builder(
                            builder: (c) => GestureDetector(
                              onTap: () => showProfile(c, store, u.id),
                              child: MouseRegion(cursor: SystemMouseCursors.click, child: Avatar(store, u, size: 40)),
                            ),
                          )
                        : Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              hhmm(m.at),
                              textAlign: TextAlign.right,
                              style: TextStyle(fontSize: 10, color: _hover ? n.faint : Colors.transparent, fontFeatures: const [FontFeature.tabularFigures()]),
                            ),
                          ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(child: body),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Thanh thao tác khi rê chuột (.mtools): 3 cảm xúc, thêm cảm xúc, trả lời, sửa, ghim, xoá.
  Widget _toolbar(Neo n) {
    Widget mt(String tip, VoidCallback? onTap, {String? icon, String? text, bool danger = false, bool on = false, double size = 16}) => Tooltip(
      message: tip,
      child: Hover(
        builder: (h) => GestureDetector(
          onTap: onTap,
          child: Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: h ? (danger ? n.bad : n.card2) : null, borderRadius: BorderRadius.circular(7)),
            child: text != null ? Text(text, style: const TextStyle(fontSize: 16)) : NeoIcon(icon!, size: size, color: h ? (danger ? Colors.white : n.tx) : (on ? n.acct : n.mut)),
          ),
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: n.card,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: n.line),
        boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 18, offset: Offset(0, 6))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 2,
        children: [
          for (final e in emojis.take(3)) mt('Thả $e', () => widget.onAct(e), text: e),
          Builder(builder: (c) => mt('Thêm cảm xúc', () => _emojiMore(c), icon: 'smile')),
          mt('Trả lời', () => widget.onAct('reply'), icon: 'reply'),
          if (mine) mt('Sửa', () => widget.onAct('edit'), icon: 'edit', size: 15),
          if (m.kind == 'c' && widget.mod) mt(m.pinned ? 'Bỏ ghim' : 'Ghim', () => widget.onAct('pin'), icon: 'thumbtack', size: 15, on: m.pinned),
          if (mine || (m.kind == 'c' && widget.mod)) mt('Xoá', () => widget.onAct('delete'), icon: 'trash', size: 15, danger: true),
        ],
      ),
    );
  }

  /// Tin của Neox (miniMd của web): dòng `# …` đậm và to hơn chút, `- ` thành `• `, `**chữ**` đậm.
  List<InlineSpan> _md(String body, Neo n) {
    final out = <InlineSpan>[];
    for (final (i, raw) in body.split('\n').indexed) {
      if (i > 0) out.add(const TextSpan(text: '\n'));
      final h = RegExp(r'^#{1,3} (.+)$').firstMatch(raw);
      if (h != null) {
        out.add(TextSpan(text: h.group(1), style: TextStyle(fontWeight: FontWeight.w700, fontSize: widget.fontSize * 1.08)));
        continue;
      }
      final line = raw.replaceFirst(RegExp(r'^- '), '• ');
      var k = 0;
      for (final b in RegExp(r'\*\*([^*\n]+)\*\*').allMatches(line)) {
        out
          ..addAll(_spans(line.substring(k, b.start), n))
          ..add(TextSpan(text: b.group(1), style: const TextStyle(fontWeight: FontWeight.w700)));
        k = b.end;
      }
      out.addAll(_spans(line.substring(k), n));
    }
    return out;
  }

  /// Chữ của tin: @tên được tô và bấm mở hồ sơ, link http(s) bấm được (renderBody + linkify của web).
  List<InlineSpan> _spans(String body, Neo n) {
    final byName = {
      for (final u in store.users.values)
        if (body.contains('@${u.name}')) '@${u.name}': u,
    };
    final names = byName.keys.toList()..sort((a, b) => b.length.compareTo(a.length));
    final re = RegExp([...names.map(RegExp.escape), urlPattern].join('|'));
    final out = <InlineSpan>[];
    var i = 0;
    for (final mt in re.allMatches(body)) {
      if (mt.start > i) out.add(TextSpan(text: body.substring(i, mt.start)));
      final t = mt.group(0)!;
      final u = byName[t];
      if (u != null) {
        final me = u.id == store.myId;
        out.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: Builder(
              builder: (c) => GestureDetector(
                onTap: () => showProfile(c, store, u.id),
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(color: me ? _yellow.withValues(alpha: .30) : n.acc.withValues(alpha: .16), borderRadius: BorderRadius.circular(4)),
                    child: Text(
                      t,
                      style: TextStyle(
                        fontSize: widget.fontSize,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        color: me ? (Theme.of(context).brightness == Brightness.dark ? const Color(0xFFFFD95A) : const Color(0xFF8A6200)) : n.acct,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      } else {
        out.add(
          TextSpan(
            text: t,
            recognizer: _tap(t, () => launchUrl(Uri.parse(t), mode: LaunchMode.externalApplication)),
            mouseCursor: SystemMouseCursors.click,
            style: TextStyle(color: n.acct, decoration: TextDecoration.underline, decorationColor: n.acct),
          ),
        );
      }
      i = mt.end;
    }
    if (i < body.length) out.add(TextSpan(text: body.substring(i)));
    return out;
  }

  /// Thông báo bắt buộc đọc (ackBar của web): người nhận bấm "Tôi đã đọc"; người đăng, Nhân sự, quản trị xem ai đã đọc.
  Widget _ackBar(Neo n, Map ack) {
    final by = ((ack['by'] ?? []) as List).cast<int>();
    final done = by.contains(store.myId);
    final canSee = mine || store.me['isHr'] == true || store.me['isAdmin'] == true;
    final ok = done || mine;
    final warn = n.warn;
    final ch = store.channelOf(m.conv);
    final total = ch == null
        ? 0
        : store.users.values.where((u) => u.id != m.userId && !u.bot && (ch.deptId == null || u.deptId == ch.deptId || store.departments.where((d) => d['id'] == u.deptId).firstOrNull?['kind'] == 'leadership')).length;
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: ok ? n.card2 : warn.withValues(alpha: .13),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: ok ? n.line : warn.withValues(alpha: .35)),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          NeoIcon('bell', size: 14, color: ok ? n.mut : warn),
          const Text('Thông báo cần xác nhận', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          if (canSee)
            GestureDetector(
              onTap: _ackWho,
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: Text(
                  '${by.length}/${total == 0 ? '?' : total} đã đọc',
                  style: TextStyle(color: n.acct, fontSize: 13, fontWeight: FontWeight.w700, decoration: TextDecoration.underline, decorationColor: n.acct),
                ),
              ),
            )
          else
            Text('${by.length} người đã đọc', style: TextStyle(color: n.faint, fontSize: 13)),
          if (!mine)
            done
                ? Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(color: n.good.withValues(alpha: .14), borderRadius: BorderRadius.circular(999)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        NeoIcon('check', size: 12, color: n.good),
                        Text(
                          'Bạn đã đọc',
                          style: TextStyle(color: n.good, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  )
                : WebBtn('Tôi đã đọc', icon: 'check', small: true, primary: true, onTap: _ackDo),
        ],
      ),
    );
  }

  Future<void> _ackDo() async {
    try {
      final r = await store.api.post('/api/messages/${m.id}/ack') as Map;
      m.j['ack'] = (r['message'] as Map)['ack']; // máy chủ cũng báo qua kết nối trực tiếp; cập nhật ngay cho nhanh
      if (mounted) setState(() {});
    } on ApiError catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _ackWho() async {
    final Map d;
    try {
      d = await store.api.get('/api/messages/${m.id}/ack') as Map;
    } on ApiError catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      return;
    }
    if (!mounted) return;
    final read = (d['read'] as List).cast<Map>(), unread = (d['unread'] as List).cast<Map>();
    Widget row(Map x, bool isRead) {
      final at = isRead ? DateTime.fromMillisecondsSinceEpoch(x['at'] as int) : null;
      return ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        leading: Avatar(store, store.userById(x['userId'] as int), size: 28),
        title: Text('${x['name']}'),
        subtitle: at != null ? Text(fmtWhen(at)) : null,
      );
    }

    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Ai đã đọc thông báo'),
        content: SizedBox(
          width: 420,
          child: ListView(
            shrinkWrap: true,
            children: [
              Text('Chưa đọc · ${unread.length}', style: const TextStyle(fontWeight: FontWeight.w700)),
              if (unread.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('Mọi người đã đọc hết. 🎉')),
              for (final x in unread) row(x, false),
              const SizedBox(height: 14),
              Text('Đã đọc · ${read.length}', style: const TextStyle(fontWeight: FontWeight.w700)),
              for (final x in read) row(x, true),
            ],
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Đóng'))],
      ),
    );
  }
}

/// Đặt bảng nhỏ ngay trên chỗ bấm, canh phải (openEmojiMore của web).
class _Above extends SingleChildLayoutDelegate {
  _Above(this.r);
  final Rect r;
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) => c.loosen();
  @override
  Offset getPositionForChild(Size size, Size child) => Offset((r.right - child.width).clamp(8, size.width - child.width - 8), (r.top - child.height - 6).clamp(8, size.height));
  @override
  bool shouldRelayout(_Above old) => old.r != r;
}

/// Link trong tin nhắn (linkify của web): http(s)://… không lấy dấu câu ở cuối.
const urlPattern = r'''https?://[^\s<]+[^\s<.,;:!?)\]'"]''';

/// Trích dẫn tin được trả lời (.rq): bấm là cuộn tới tin gốc.
class _ReplyLine extends StatelessWidget {
  const _ReplyLine(this.store, this.r, {required this.onTap});
  final Store store;
  final Map<String, dynamic> r;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final who = store.userById(r['userId'] as int).name;
    final del = r['deleted'] == true;
    final text = del ? 'Tin nhắn đã bị xoá' : ((r['body'] as String?)?.isNotEmpty == true ? r['body'] as String : (r['hasFiles'] == true ? '[Tệp đính kèm]' : ''));
    return Hover(
      builder: (h) => GestureDetector(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: Row(
            spacing: 6,
            children: [
              NeoIcon('reply', size: 13, color: n.mut),
              Text(
                who,
                style: TextStyle(color: n.tx, fontSize: 12, fontWeight: FontWeight.w700),
              ),
              Flexible(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: h ? n.tx : n.mut, fontSize: 12, fontStyle: del ? FontStyle.italic : null),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ô màu ghi loại tệp (.fk): PDF đỏ, DOC xanh…
class _Fk extends StatelessWidget {
  const _Fk(this.label, this.color, {this.small = false});
  final String label;
  final Color color;
  final bool small;
  @override
  Widget build(BuildContext context) => Container(
    constraints: BoxConstraints(minWidth: small ? 34 : 44),
    height: small ? 34 : 40,
    padding: const EdgeInsets.symmetric(horizontal: 4),
    alignment: Alignment.center,
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(8)),
    child: Text(
      label,
      style: TextStyle(fontSize: small ? 9 : 11, fontWeight: FontWeight.w800, color: Colors.white),
    ),
  );
}

/// fileKind của web: nhãn + màu theo loại tệp.
(String, Color) _fileKind(Map f) {
  final mime = (f['mime'] ?? '') as String;
  final name = (f['name'] ?? '') as String;
  bool has(String p) => RegExp(p).hasMatch(mime);
  if (has('pdf')) return ('PDF', const Color(0xFFE5484D));
  if (has('word|msword')) return ('DOC', const Color(0xFF2F6BFF));
  if (has('sheet|excel|csv')) return ('XLS', const Color(0xFF1F9D55));
  if (has('presentation|powerpoint')) return ('PPT', const Color(0xFFE0884F));
  if (has('zip|rar|7z')) return ('ZIP', const Color(0xFF8B95A5));
  if (has(r'^video')) return ('VIDEO', const Color(0xFFA35BF0));
  if (has(r'^audio')) return ('AUDIO', const Color(0xFF14A38B));
  if (has(r'^text|json')) return ('TXT', const Color(0xFF64748B));
  final ext = name.contains('.') ? name.split('.').last : 'FILE';
  return (ext.characters.take(4).toString().toUpperCase(), const Color(0xFF64748B));
}

/// Tải tệp về máy (thư mục Tải về; máy không có thì thư mục tạm) rồi trả đường dẫn.
Future<String> _fetch(Store store, Map f, {bool keep = false}) async {
  final dir = keep ? (await getDownloadsDirectory() ?? await getTemporaryDirectory()) : await getTemporaryDirectory();
  final safe = (f['name'] as String? ?? 'tep').replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
  final path = '${dir.path}${Platform.pathSeparator}${keep ? '' : '${f['id']}_'}$safe';
  final file = File(path);
  if (keep || !await file.exists()) {
    final r = await http.get(Uri.parse(store.api.abs(f['url'] as String)), headers: store.api.authHeaders);
    if (r.statusCode != 200) throw Exception('${r.statusCode}');
    await file.writeAsBytes(r.bodyBytes);
  }
  return path;
}

Future<void> _download(BuildContext context, Store store, Map f) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final p = await _fetch(store, f, keep: true);
    messenger.showSnackBar(SnackBar(content: Text('Đã lưu vào $p')));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Không tải được tệp: $e')));
  }
}

/// Ảnh trong tin (.mimgs): 1 ảnh giữ tỉ lệ (cao tối đa 320), nhiều ảnh xếp lưới vuông 2–3 cột; bấm để xem lớn.
class _Images extends StatelessWidget {
  const _Images(this.store, this.imgs);
  final Store store;
  final List<Map<String, dynamic>> imgs;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    Widget tile(Map f, {double? side}) {
      final url = store.api.abs(f['url'] as String);
      final img = Image.network(
        url,
        headers: store.api.authHeaders,
        fit: side == null ? BoxFit.contain : BoxFit.cover,
        width: side,
        height: side,
        errorBuilder: (_, _, _) => SizedBox.square(
          dimension: side ?? 120,
          child: Center(child: NeoIcon('image', size: 24, color: n.faint)),
        ),
      );
      return GestureDetector(
        onTap: () => openLightbox(context, store, f),
        child: MouseRegion(
          cursor: SystemMouseCursors.zoomIn,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: side == null ? img : ColoredBox(color: n.card2, child: img),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: LayoutBuilder(
        builder: (context, c) {
          final w = c.maxWidth < 420 ? c.maxWidth : 420.0;
          if (imgs.length == 1) {
            return ConstrainedBox(constraints: BoxConstraints(maxWidth: w, maxHeight: 320), child: tile(imgs.first));
          }
          final cols = imgs.length == 3 ? 3 : 2;
          final side = (w - 4 * (cols - 1)) / cols;
          return SizedBox(
            width: w,
            child: Wrap(spacing: 4, runSpacing: 4, children: [for (final f in imgs) tile(f, side: side)]),
          );
        },
      ),
    );
  }
}

/// Xem ảnh lớn (lightbox của web): nền tối, ảnh giữa màn hình, tên tệp + Tải về + Đóng; bấm ra ngoài là đóng.
Future<void> openLightbox(BuildContext context, Store store, Map f) => showGeneralDialog(
  context: context,
  barrierDismissible: true,
  barrierLabel: 'Đóng',
  barrierColor: const Color(0xE004060A),
  transitionDuration: const Duration(milliseconds: 150),
  transitionBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
  pageBuilder: (c, _, _) {
    final size = MediaQuery.sizeOf(c);
    final url = store.api.abs(f['url'] as String);
    return Material(
      type: MaterialType.transparency,
      child: GestureDetector(
        onTap: () => Navigator.pop(c),
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 12,
            children: [
              Flexible(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: size.height - 110),
                  child: InteractiveViewer(
                    maxScale: 6,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 60, offset: Offset(0, 20))],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.network(url, headers: store.api.authHeaders),
                      ),
                    ),
                  ),
                ),
              ),
              GestureDetector(
                onTap: () {}, // thanh dưới không đóng khi bấm
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 10,
                  children: [
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: size.width * .5),
                      child: Text(
                        '${f['name'] ?? ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 15),
                      ),
                    ),
                    WebBtn('Tải về', icon: 'download', small: true, onTap: () => _download(c, store, f)),
                    WebBtn('Đóng', small: true, onTap: () => Navigator.pop(c)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  },
);

/// Tệp không phải ảnh: thẻ tệp (.fcard) có nút Xem (PDF, chữ) và Tải về; video là ô bấm để phát (.mvid của bản máy tính).
class FileView extends StatelessWidget {
  const FileView(this.store, this.f, {super.key});
  final Store store;
  final Map<String, dynamic> f;

  Future<void> _open(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      messenger.showSnackBar(const SnackBar(content: Text('Đang mở tệp…'), duration: Duration(seconds: 1)));
      final path = await _fetch(store, f);
      if (!await launchUrl(Uri.file(path))) throw Exception('không mở được');
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Không mở được tệp: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final mime = (f['mime'] ?? '') as String;
    final name = (f['name'] as String?) ?? 'tệp';
    if (RegExp(r'^video/(mp4|webm)$').hasMatch(mime)) {
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Semantics(
          button: true,
          label: 'Xem video $name',
          child: GestureDetector(
            onTap: () => _open(context),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Container(
                width: 320,
                constraints: const BoxConstraints(minHeight: 64),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: n.card2,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: n.line),
                ),
                child: Row(
                  spacing: 10,
                  children: [
                    NeoIcon('play', size: 30, color: n.acct),
                    Expanded(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: n.tx),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    final (k, c) = _fileKind(f);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: GestureDetector(
        onTap: () => _open(context),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 420),
            padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
            decoration: BoxDecoration(
              color: n.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: n.line),
            ),
            child: Row(
              spacing: 10,
              children: [
                _Fk(k, c),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                      ),
                      Text(_fmtSize((f['size'] as num?) ?? 0), style: TextStyle(fontSize: 12, color: n.mut)),
                    ],
                  ),
                ),
                if (RegExp(r'pdf|text/plain').hasMatch(mime)) IconBox('expand', tip: 'Xem', iconSize: 16, onTap: () => _open(context)),
                IconBox('download', tip: 'Tải về', iconSize: 16, onTap: () => _download(context, store, f)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Ô cảm xúc dưới tin nhắn, có chuyển động: hiện ra thì nảy, đổi số thì emoji bật lên và số trượt,
/// rê chuột thì nhấc nhẹ, bấm thì lún xuống.
class _RxChip extends StatefulWidget {
  const _RxChip({super.key, required this.emoji, required this.count, required this.mine, required this.who, required this.onTap});
  final String emoji;
  final int count;
  final bool mine;
  final String who;
  final VoidCallback onTap;
  @override
  State<_RxChip> createState() => _RxChipState();
}

class _RxChipState extends State<_RxChip> with TickerProviderStateMixin {
  late final _enter = AnimationController(vsync: this, duration: const Duration(milliseconds: 420))..forward();
  late final _pop = AnimationController(vsync: this, duration: const Duration(milliseconds: 380));
  bool _hover = false, _down = false, _up = true;

  @override
  void didUpdateWidget(_RxChip old) {
    super.didUpdateWidget(old);
    if (old.count != widget.count) {
      _up = widget.count > old.count;
      _pop.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _enter.dispose();
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final on = widget.mine;
    return Tooltip(
      message: widget.who,
      child: ScaleTransition(
        scale: CurvedAnimation(parent: _enter, curve: Curves.elasticOut),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            onTapDown: (_) => setState(() => _down = true),
            onTapCancel: () => setState(() => _down = false),
            onTapUp: (_) => setState(() => _down = false),
            onTap: widget.onTap,
            child: AnimatedScale(
              scale: _down ? .9 : (_hover ? 1.06 : 1),
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOut,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                height: 26,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: on ? Color.alphaBlend(n.acc.withValues(alpha: .14), n.card2) : n.card2,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: on || _hover ? n.acc : n.line),
                  boxShadow: _hover ? [BoxShadow(color: n.acc.withValues(alpha: .25), blurRadius: 8)] : const [],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    AnimatedBuilder(
                      animation: _pop, // emoji nảy 1 → 1.35 → 1 khi số đổi; to và nghiêng nhẹ khi rê chuột
                      builder: (_, child) {
                        final t = _pop.value;
                        final bump = t == 0 ? 0.0 : (t < .4 ? t / .4 : 1 - (t - .4) / .6) * .35;
                        return Transform.scale(scale: 1 + bump + (_hover ? .12 : 0), child: Transform.rotate(angle: (_hover ? -.12 : 0) + bump * .4, child: child));
                      },
                      child: Text(widget.emoji, style: const TextStyle(fontSize: 14)),
                    ),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      transitionBuilder: (c, a) {
                        final inc = c.key == ValueKey(widget.count);
                        final from = Offset(0, (inc ? 1 : -1) * (_up ? .7 : -.7));
                        return ClipRect(
                          child: SlideTransition(
                            position: Tween(begin: from, end: Offset.zero).animate(a),
                            child: FadeTransition(opacity: a, child: c),
                          ),
                        );
                      },
                      child: Text(
                        '${widget.count}',
                        key: ValueKey(widget.count),
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: n.tx),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
