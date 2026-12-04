import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart';
import 'profile.dart';

const _maxFile = 50 * 1048576; // máy chủ nhận tối đa 50 MB mỗi tệp

/// Khung chat của cuộc trò chuyện đang mở (kênh hoặc tin nhắn riêng).
class ChatPane extends StatefulWidget {
  const ChatPane(this.store, {super.key, this.showBack = false});
  final Store store;
  final bool showBack;
  @override
  State<ChatPane> createState() => _ChatPaneState();
}

class _ChatPaneState extends State<ChatPane> {
  final _scroll = ScrollController();
  final _input = TextEditingController();
  final _focus = FocusNode();
  bool _loadingOlder = false;
  final Set<String> _noMore = {};
  bool _sending = false;
  Message? _replyTo;
  final List<PendingFile> _files = [];
  String? _mentionQuery; // đang gõ "@..." thì gợi ý người

  Store get s => widget.store;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_maybeOlder);
    _input.addListener(_onInput);
    // Enter gửi, Shift+Enter xuống dòng (máy tính). Esc bỏ trả lời.
    _focus.onKeyEvent = (node, e) {
      if (e is! KeyDownEvent) return KeyEventResult.ignored;
      if (e.logicalKey == LogicalKeyboardKey.enter && !HardwareKeyboard.instance.isShiftPressed) {
        final sug = _suggestions();
        if (sug.isNotEmpty) {
          _pickMention(sug.first);
        } else {
          _send();
        }
        return KeyEventResult.handled;
      }
      if (e.logicalKey == LogicalKeyboardKey.escape && (_replyTo != null || _mentionQuery != null)) {
        setState(() {
          _replyTo = null;
          _mentionQuery = null;
        });
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    };
  }

  @override
  void dispose() {
    _scroll.dispose();
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onInput() {
    if (_input.text.isNotEmpty) s.sendTyping();
    final sel = _input.selection.baseOffset;
    final before = sel < 0 ? _input.text : _input.text.substring(0, sel);
    final m = RegExp(r'(^|\s)@([^\s@]{0,20})$').firstMatch(before);
    final q = s.conv?.startsWith('c:') == true && m != null ? m.group(2) : null;
    if (q != _mentionQuery) setState(() => _mentionQuery = q);
  }

  List<User> _suggestions() {
    final q = _mentionQuery;
    if (q == null) return const [];
    final f = foldVi(q);
    return s.users.values.where((u) => u.id != s.myId && foldVi(u.name).split(' ').any((w) => w.startsWith(f)) || (f.isEmpty && u.id != s.myId)).take(6).toList();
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

  Future<void> _attach() async {
    final picked = await FilePicker.pickFiles();
    for (final f in picked) {
      if ((await f.length() ?? 0) > _maxFile) {
        _toast('${f.name} lớn hơn 50 MB, không gửi được');
        continue;
      }
      _files.add(PendingFile(f.name, await f.readAsBytes()));
    }
    setState(() {});
    _focus.requestFocus();
  }

  Future<void> _send() async {
    final t = _input.text;
    if ((t.trim().isEmpty && _files.isEmpty) || _sending) return;
    setState(() => _sending = true);
    try {
      await s.send(t, files: List.of(_files), replyTo: _replyTo?.id);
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
          setState(() => _replyTo = m);
          _focus.requestFocus();
        case 'edit':
          final t = await showDialog<String>(context: context, builder: (_) => _EditDialog(m.body));
          if (t != null && t.trim() != m.body) await s.edit(m, t);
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
      listenable: s,
      builder: (context, _) {
        final key = s.conv;
        if (key == null) {
          return Center(child: Text('Chọn một kênh để bắt đầu', style: TextStyle(color: n.mut)));
        }
        final ch = s.channelOf(key);
        final dm = s.dmOf(key);
        final list = s.messages[key];
        final canSend = dm?.canSend ?? true;
        final typingNow = s.typingIn(key);
        final sug = _suggestions();
        return Column(
          children: [
            _Header(s, key, showBack: widget.showBack),
            Expanded(
              child: list == null
                  ? const Center(child: CircularProgressIndicator())
                  : list.isEmpty
                  ? Center(
                      child: Text(dm != null ? 'Bắt đầu trò chuyện với ${dm.other['name']}' : 'Chưa có tin nhắn nào trong #${ch?.name ?? ''}', style: TextStyle(color: n.mut)),
                    )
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
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (newDay) _DaySep(dayLabel(m.at)),
                              MessageTile(s, m, head: head, onAct: (w) => _act(m, w)),
                            ],
                          );
                        },
                      ),
                    ),
            ),
            if (sug.isNotEmpty)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: n.card,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: n.line),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final u in sug)
                      ListTile(
                        dense: true,
                        leading: Avatar(s, u, size: 24),
                        title: Text(u.name),
                        onTap: () {
                          _pickMention(u);
                          _focus.requestFocus();
                        },
                      ),
                  ],
                ),
              ),
            SizedBox(
              height: 20,
              child: typingNow.isEmpty
                  ? null
                  : Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Text(typingNow.length == 1 ? '${typingNow.first.name} đang nhập…' : '${typingNow.length} người đang nhập…', style: TextStyle(color: n.mut, fontSize: 12)),
                    ),
            ),
            if (!canSend)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Text(dm?.bot == true ? 'Neox chỉ gửi nhắc việc, không nhận tin nhắn.' : 'Hai người không còn cùng công ty nên không nhắn tiếp được.', style: TextStyle(color: n.mut)),
              )
            else
              _composer(n, ch, dm),
          ],
        );
      },
    );
  }

  Widget _composer(Neo n, Channel? ch, DmThread? dm) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Container(
        decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(12)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_replyTo != null)
              Container(
                padding: const EdgeInsets.fromLTRB(14, 8, 4, 0),
                child: Row(
                  children: [
                    Icon(Icons.reply, size: 16, color: n.mut),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Trả lời ${s.userById(_replyTo!.userId).name}: ${_replyTo!.body}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: n.mut, fontSize: 13),
                      ),
                    ),
                    IconButton(tooltip: 'Bỏ trả lời', visualDensity: VisualDensity.compact, iconSize: 16, onPressed: () => setState(() => _replyTo = null), icon: const Icon(Icons.close)),
                  ],
                ),
              ),
            if (_files.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final f in _files)
                      InputChip(
                        avatar: const Icon(Icons.attach_file, size: 16),
                        label: Text(f.name, overflow: TextOverflow.ellipsis),
                        onDeleted: () => setState(() => _files.remove(f)),
                        deleteButtonTooltipMessage: 'Bỏ tệp này',
                      ),
                  ],
                ),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                IconButton(
                  tooltip: 'Đính kèm tệp',
                  onPressed: _sending ? null : _attach,
                  icon: Icon(Icons.add_circle_outline, color: n.mut),
                ),
                Expanded(
                  child: TextField(
                    controller: _input,
                    focusNode: _focus,
                    minLines: 1,
                    maxLines: 8,
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    decoration: InputDecoration(
                      hintText: dm != null ? 'Nhắn ${dm.other['name']}' : 'Nhắn #${ch?.name ?? ''}',
                      fillColor: Colors.transparent,
                      border: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Gửi',
                  onPressed: _sending ? null : _send,
                  icon: _sending ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Icon(Icons.send_rounded, color: n.acc),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.s, this.convKey, {required this.showBack});
  final Store s;
  final String convKey;
  final bool showBack;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final ch = s.channelOf(convKey);
    final dm = s.dmOf(convKey);
    return Container(
      height: 54,
      padding: EdgeInsets.only(left: showBack ? 4 : 16, right: 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: n.line)),
      ),
      child: Row(
        children: [
          if (showBack) IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.arrow_back), tooltip: 'Quay lại'),
          if (dm != null) ...[
            Avatar(s, s.userById(dm.otherId), size: 28, online: s.online.contains(dm.otherId)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    dm.other['name'] as String? ?? '',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(s.online.contains(dm.otherId) ? 'Đang trực tuyến' : 'Ngoại tuyến', style: TextStyle(color: n.mut, fontSize: 12)),
                ],
              ),
            ),
          ] else ...[
            Icon(Icons.tag, color: n.faint, size: 20),
            const SizedBox(width: 6),
            Text(ch?.name ?? '', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            if ((ch?.topic ?? '').isNotEmpty) ...[
              Container(width: 1, height: 20, color: n.line, margin: const EdgeInsets.symmetric(horizontal: 12)),
              Expanded(
                child: Text(
                  ch!.topic,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: n.mut, fontSize: 13),
                ),
              ),
            ] else
              const Spacer(),
          ],
          _HeadActions(s, convKey),
        ],
      ),
    );
  }
}

/// Nút ở đầu cuộc trò chuyện: tin đã ghim, tìm tin nhắn.
class _HeadActions extends StatelessWidget {
  const _HeadActions(this.s, this.convKey);
  final Store s;
  final String convKey;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(tooltip: 'Tin đã ghim', onPressed: () => _pins(context), icon: Icon(Icons.push_pin_outlined, color: n.mut, size: 20)),
      IconButton(tooltip: 'Tìm tin nhắn', onPressed: () => showDialog(context: context, builder: (_) => SearchDialog(s)), icon: Icon(Icons.search, color: n.mut, size: 20)),
    ]);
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
    showDialog(
      context: context,
      builder: (c) => _ResultDialog(s, 'Tin đã ghim · ${list.length}', list, empty: 'Chưa có tin nào được ghim.'),
    );
  }
}

/// Tìm tin nhắn trong các kênh mình xem được và tin nhắn riêng của mình (gõ không dấu cũng tìm được).
class SearchDialog extends StatefulWidget {
  const SearchDialog(this.s, {super.key});
  final Store s;
  @override
  State<SearchDialog> createState() => _SearchDialogState();
}

class _SearchDialogState extends State<SearchDialog> {
  List<Message>? _res;
  bool _busy = false;
  Future<void> _go(String q) async {
    if (q.trim().isEmpty) return;
    setState(() => _busy = true);
    try {
      final r = await widget.s.api.get('/api/search?q=${Uri.encodeQueryComponent(q)}') as Map;
      _res = [...(r['channel'] as List), ...(r['dm'] as List)].map((m) => Message((m as Map).cast<String, dynamic>())).toList()..sort((a, b) => b.at.compareTo(a.at));
    } catch (_) {
      _res = [];
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => _ResultDialog(
        widget.s,
        'Tìm tin nhắn',
        _res ?? const [],
        empty: _res == null ? 'Gõ từ cần tìm rồi bấm Enter.' : 'Không tìm thấy tin nào.',
        top: Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextField(autofocus: true, textInputAction: TextInputAction.search, onSubmitted: _go, decoration: InputDecoration(hintText: 'Tìm theo nội dung', prefixIcon: const Icon(Icons.search), suffixIcon: _busy ? const Padding(padding: EdgeInsets.all(12), child: SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))) : null)),
        ),
      );
}

class _ResultDialog extends StatelessWidget {
  const _ResultDialog(this.s, this.title, this.list, {required this.empty, this.top});
  final Store s;
  final String title;
  final List<Message> list;
  final String empty;
  final Widget? top;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 620),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [Expanded(child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))), IconButton(tooltip: 'Đóng', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close))]),
            const SizedBox(height: 8),
            ?top,
            if (list.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Text(empty, textAlign: TextAlign.center, style: TextStyle(color: n.mut))),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final m in list)
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      Navigator.pop(context);
                      s.go('chat');
                      s.open(m.conv);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Avatar(s, s.userById(m.userId), size: 30),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text.rich(TextSpan(children: [
                              TextSpan(text: s.userById(m.userId).name, style: const TextStyle(fontWeight: FontWeight.w700)),
                              TextSpan(text: '  ${s.titleOf(m.conv)} · ${dayLabel(m.at)} ${hhmm(m.at)}', style: TextStyle(color: n.faint, fontSize: 12)),
                            ])),
                            const SizedBox(height: 2),
                            Text(m.body.isEmpty ? '📎 Tệp đính kèm' : m.body, maxLines: 3, overflow: TextOverflow.ellipsis),
                          ]),
                        ),
                      ]),
                    ),
                  ),
              ]),
            ),
          ]),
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Expanded(child: Divider(color: n.line)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              label,
              style: TextStyle(color: n.faint, fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
          Expanded(child: Divider(color: n.line)),
        ],
      ),
    );
  }
}

/// Một tin nhắn. Máy tính: rê chuột hiện thanh thao tác. Điện thoại: nhấn giữ mở bảng thao tác.
class MessageTile extends StatefulWidget {
  const MessageTile(this.store, this.m, {super.key, required this.head, required this.onAct});
  final Store store;
  final Message m;
  final bool head;
  final void Function(String what) onAct;
  @override
  State<MessageTile> createState() => _MessageTileState();
}

class _MessageTileState extends State<MessageTile> {
  bool _hover = false;

  Store get store => widget.store;
  Message get m => widget.m;
  bool get mine => m.userId == store.myId;

  List<(String, IconData, String)> _actions() => [
    ('reply', Icons.reply, 'Trả lời'),
    if (m.body.isNotEmpty) ('copy', Icons.copy, 'Chép chữ'),
    if (mine && !m.deleted) ('edit', Icons.edit_outlined, 'Sửa'),
    if (m.kind == 'c') ('pin', Icons.push_pin_outlined, m.pinned ? 'Bỏ ghim' : 'Ghim'),
    ('delete', Icons.delete_outline, 'Xoá'),
  ];

  Future<void> _sheet() async {
    final n = context.neo;
    final w = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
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
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => Navigator.pop(c, e),
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Text(e, style: const TextStyle(fontSize: 24)),
                      ),
                    ),
                ],
              ),
            ),
            Divider(color: n.line),
            for (final a in _actions())
              ListTile(
                leading: Icon(a.$2, color: a.$1 == 'delete' ? n.bad : null),
                title: Text(a.$3, style: TextStyle(color: a.$1 == 'delete' ? n.bad : null)),
                onTap: () => Navigator.pop(c, a.$1),
              ),
          ],
        ),
      ),
    );
    if (w != null) widget.onAct(w);
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    if (m.sys != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Text(
          m.body,
          textAlign: TextAlign.center,
          style: TextStyle(color: n.mut, fontSize: 13, fontStyle: FontStyle.italic),
        ),
      );
    }
    final u = store.userById(m.userId);
    final mentioned = m.mentions.contains(store.myId);
    final rx = m.reactions;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (m.reply != null) _ReplyLine(store, m.reply!),
        if (widget.head)
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: Text(
                  u.name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 8),
              Text(hhmm(m.at), style: TextStyle(color: n.faint, fontSize: 12)),
              if (m.pinned) ...[const SizedBox(width: 6), Icon(Icons.push_pin, size: 13, color: n.acct)],
            ],
          ),
        if (m.deleted)
          Text(
            'Tin nhắn đã bị xoá',
            style: TextStyle(color: n.faint, fontStyle: FontStyle.italic),
          )
        else if (m.body.isNotEmpty)
          Text.rich(
            TextSpan(
              children: [
                ..._withMentions(m.body, n),
                if (m.edited)
                  TextSpan(
                    text: '  (đã sửa)',
                    style: TextStyle(color: n.faint, fontSize: 12),
                  ),
              ],
            ),
            style: const TextStyle(height: 1.45),
          ),
        for (final f in m.files) FileView(store, f),
        if (rx.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final e in rx.entries)
                  Tooltip(
                    message: e.value.map((id) => store.userById(id).name).join(', '),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => widget.onAct(e.key),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: e.value.contains(store.myId) ? n.acc.withValues(alpha: .16) : n.card2,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: e.value.contains(store.myId) ? n.acc : n.line),
                        ),
                        child: Text('${e.key} ${e.value.length}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onLongPress: m.deleted ? null : _sheet,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              color: mentioned ? n.acc.withValues(alpha: .08) : (_hover ? n.card2.withValues(alpha: .5) : null),
              padding: EdgeInsets.fromLTRB(16, widget.head ? 10 : 1, 16, 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 40, child: widget.head ? GestureDetector(onTap: () => showProfile(context, store, u.id), child: MouseRegion(cursor: SystemMouseCursors.click, child: Avatar(store, u, size: 36))) : null),
                  const SizedBox(width: 12),
                  Expanded(child: body),
                ],
              ),
            ),
            if (_hover && !m.deleted)
              Positioned(
                right: 16,
                top: -12,
                child: Material(
                  elevation: 3,
                  color: n.card,
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final e in emojis.take(4)) _MiniBtn(e, () => widget.onAct(e), text: e),
                        for (final a in _actions()) _MiniBtn(a.$3, () => widget.onAct(a.$1), icon: a.$2, danger: a.$1 == 'delete'),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<InlineSpan> _withMentions(String body, Neo n) {
    final names = store.users.values.map((u) => '@${u.name}').where(body.contains).toList();
    if (names.isEmpty) return [TextSpan(text: body)];
    final re = RegExp(names.map(RegExp.escape).join('|'));
    final out = <InlineSpan>[];
    var i = 0;
    for (final mt in re.allMatches(body)) {
      if (mt.start > i) out.add(TextSpan(text: body.substring(i, mt.start)));
      out.add(
        TextSpan(
          text: mt.group(0),
          style: TextStyle(color: n.acct, fontWeight: FontWeight.w700, backgroundColor: n.acc.withValues(alpha: .12)),
        ),
      );
      i = mt.end;
    }
    if (i < body.length) out.add(TextSpan(text: body.substring(i)));
    return out;
  }
}

class _MiniBtn extends StatelessWidget {
  const _MiniBtn(this.tip, this.onTap, {this.icon, this.text, this.danger = false});
  final String tip;
  final VoidCallback onTap;
  final IconData? icon;
  final String? text;
  final bool danger;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: tip,
    child: InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: SizedBox(
        width: 32,
        height: 32,
        child: Center(
          child: text != null ? Text(text!, style: const TextStyle(fontSize: 16)) : Icon(icon, size: 18, color: danger ? context.neo.bad : context.neo.mut),
        ),
      ),
    ),
  );
}

class _EditDialog extends StatefulWidget {
  const _EditDialog(this.text);
  final String text;
  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  late final _c = TextEditingController(text: widget.text);
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Sửa tin nhắn'),
    content: SizedBox(width: 460, child: TextField(controller: _c, autofocus: true, minLines: 2, maxLines: 10)),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Thôi')),
      FilledButton(onPressed: () => Navigator.pop(context, _c.text), child: const Text('Lưu')),
    ],
  );
}

class _ReplyLine extends StatelessWidget {
  const _ReplyLine(this.store, this.r);
  final Store store;
  final Map<String, dynamic> r;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final who = store.userById(r['userId'] as int).name;
    final text = r['deleted'] == true ? 'tin đã xoá' : ((r['body'] as String?)?.isNotEmpty == true ? r['body'] as String : (r['hasFiles'] == true ? 'tệp đính kèm' : ''));
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        children: [
          Icon(Icons.subdirectory_arrow_right, size: 14, color: n.faint),
          const SizedBox(width: 4),
          Text(
            '$who ',
            style: TextStyle(color: n.mut, fontSize: 12, fontWeight: FontWeight.w700),
          ),
          Expanded(
            child: Text(
              text,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: n.faint, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

/// Ảnh hiện thẳng (bấm để phóng to); tệp khác hiện thẻ, bấm để tải về và mở bằng ứng dụng của máy.
class FileView extends StatelessWidget {
  const FileView(this.store, this.f, {super.key});
  final Store store;
  final Map<String, dynamic> f;

  Future<void> _open(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final dir = await getTemporaryDirectory();
      final path = '${dir.path}${Platform.pathSeparator}${f['id']}_${(f['name'] as String? ?? 'tep').replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}';
      final file = File(path);
      if (!await file.exists()) {
        messenger.showSnackBar(const SnackBar(content: Text('Đang tải tệp…'), duration: Duration(seconds: 1)));
        final r = await http.get(Uri.parse(store.api.abs(f['url'] as String)), headers: store.api.authHeaders);
        if (r.statusCode != 200) throw Exception('${r.statusCode}');
        await file.writeAsBytes(r.bodyBytes);
      }
      if (!await launchUrl(Uri.file(path))) throw Exception('không mở được');
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Không mở được tệp: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final url = store.api.abs(f['url'] as String);
    if (f['image'] == true) {
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: GestureDetector(
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _ImageViewer(url, store.api.authHeaders, f['name'] as String? ?? ''))),
          child: MouseRegion(
            cursor: SystemMouseCursors.zoomIn,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360, maxHeight: 260),
                child: Image.network(url, headers: store.api.authHeaders, fit: BoxFit.contain, errorBuilder: (_, _, _) => _chip(n, context)),
              ),
            ),
          ),
        ),
      );
    }
    return Padding(padding: const EdgeInsets.only(top: 6), child: _chip(n, context));
  }

  Widget _chip(Neo n, BuildContext context) {
    final size = (f['size'] as num? ?? 0).toDouble();
    final kb = size < 1048576 ? '${(size / 1024).toStringAsFixed(0)} KB' : '${(size / 1048576).toStringAsFixed(1)} MB';
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => _open(context),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 360),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: n.card2,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: n.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.insert_drive_file_outlined, color: n.mut),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                f['name'] as String? ?? 'tệp',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 8),
            Text(kb, style: TextStyle(color: n.faint, fontSize: 12)),
            const SizedBox(width: 6),
            Icon(Icons.download_outlined, size: 18, color: n.mut),
          ],
        ),
      ),
    );
  }
}

class _ImageViewer extends StatelessWidget {
  const _ImageViewer(this.url, this.headers, this.name);
  final String url;
  final Map<String, String> headers;
  final String name;
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      title: Text(name, style: const TextStyle(fontSize: 15)),
    ),
    body: InteractiveViewer(
      maxScale: 6,
      child: Center(child: Image.network(url, headers: headers)),
    ),
  );
}
