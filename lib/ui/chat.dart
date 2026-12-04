import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart';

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
  final Set<int> _noMore = {};
  bool _sending = false;

  Store get s => widget.store;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_maybeOlder);
    // Enter gửi, Shift+Enter xuống dòng (máy tính)
    _focus.onKeyEvent = (node, e) {
      if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.enter && !HardwareKeyboard.instance.isShiftPressed) {
        _send();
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

  // Danh sách đảo ngược (tin mới ở dưới): cuộn gần đỉnh thì tải tin cũ hơn.
  Future<void> _maybeOlder() async {
    final id = s.channelId;
    if (id == null || _loadingOlder || _noMore.contains(id)) return;
    if (_scroll.position.pixels < _scroll.position.maxScrollExtent - 300) return;
    _loadingOlder = true;
    try {
      if (!await s.loadOlder(id)) _noMore.add(id);
    } catch (_) {
    } finally {
      _loadingOlder = false;
    }
  }

  Future<void> _send() async {
    final t = _input.text;
    if (t.trim().isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await s.send(t);
      _input.clear();
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } on ApiError catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _sending = false);
      _focus.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final ch = s.channel;
        if (ch == null) return Center(child: Text('Chọn một kênh để bắt đầu', style: TextStyle(color: n.mut)));
        final list = s.messages[ch.id];
        return Column(children: [
          Container(
            height: 52,
            padding: EdgeInsets.only(left: widget.showBack ? 4 : 16, right: 12),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: n.line))),
            child: Row(children: [
              if (widget.showBack) IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.arrow_back), tooltip: 'Quay lại'),
              Icon(Icons.tag, color: n.faint, size: 20),
              const SizedBox(width: 6),
              Text(ch.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              if (ch.topic.isNotEmpty) ...[
                Container(width: 1, height: 20, color: n.line, margin: const EdgeInsets.symmetric(horizontal: 12)),
                Expanded(child: Text(ch.topic, overflow: TextOverflow.ellipsis, style: TextStyle(color: n.mut, fontSize: 13))),
              ] else
                const Spacer(),
            ]),
          ),
          Expanded(
            child: list == null
                ? const Center(child: CircularProgressIndicator())
                : list.isEmpty
                    ? Center(child: Text('Chưa có tin nhắn nào trong #${ch.name}', style: TextStyle(color: n.mut)))
                    : ListView.builder(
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
                          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            if (newDay) _DaySep(dayLabel(m.at)),
                            MessageTile(s, m, head: head),
                          ]);
                        },
                      ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
            child: Container(
              decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(12)),
              padding: const EdgeInsets.only(left: 4, right: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    focusNode: _focus,
                    minLines: 1,
                    maxLines: 8,
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    decoration: InputDecoration(hintText: 'Nhắn #${ch.name}', fillColor: Colors.transparent, border: InputBorder.none, focusedBorder: InputBorder.none),
                  ),
                ),
                IconButton(tooltip: 'Gửi', onPressed: _sending ? null : _send, icon: Icon(Icons.send_rounded, color: n.acc)),
              ]),
            ),
          ),
        ]);
      },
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
      child: Row(children: [
        Expanded(child: Divider(color: n.line)),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text(label, style: TextStyle(color: n.faint, fontSize: 12, fontWeight: FontWeight.w700))),
        Expanded(child: Divider(color: n.line)),
      ]),
    );
  }
}

class MessageTile extends StatelessWidget {
  const MessageTile(this.store, this.m, {super.key, required this.head});
  final Store store;
  final Message m;
  final bool head;

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    if (m.sys != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Text(m.body, textAlign: TextAlign.center, style: TextStyle(color: n.mut, fontSize: 13, fontStyle: FontStyle.italic)),
      );
    }
    final u = store.userById(m.userId);
    final body = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (m.reply != null) _ReplyLine(store, m.reply!),
      if (head)
        Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Flexible(child: Text(u.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
          const SizedBox(width: 8),
          Text(hhmm(m.at), style: TextStyle(color: n.faint, fontSize: 12)),
        ]),
      if (m.deleted)
        Text('Tin nhắn đã bị xoá', style: TextStyle(color: n.faint, fontStyle: FontStyle.italic))
      else if (m.body.isNotEmpty)
        SelectableText.rich(TextSpan(children: [
          TextSpan(text: m.body),
          if (m.edited) TextSpan(text: '  (đã sửa)', style: TextStyle(color: n.faint, fontSize: 12)),
        ]), style: const TextStyle(height: 1.4)),
      for (final f in m.files) _FileView(store, f),
    ]);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, head ? 10 : 1, 16, 1),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 40, child: head ? Avatar(store, u, size: 36) : null),
        const SizedBox(width: 12),
        Expanded(child: body),
      ]),
    );
  }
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
      child: Row(children: [
        Icon(Icons.subdirectory_arrow_right, size: 14, color: n.faint),
        const SizedBox(width: 4),
        Text('$who ', style: TextStyle(color: n.mut, fontSize: 12, fontWeight: FontWeight.w700)),
        Expanded(child: Text(text, overflow: TextOverflow.ellipsis, style: TextStyle(color: n.faint, fontSize: 12))),
      ]),
    );
  }
}

class _FileView extends StatelessWidget {
  const _FileView(this.store, this.f);
  final Store store;
  final Map<String, dynamic> f;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final url = store.api.abs(f['url'] as String);
    if (f['image'] == true) {
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360, maxHeight: 260),
            child: Image.network(url, headers: store.api.authHeaders, fit: BoxFit.contain, errorBuilder: (_, _, _) => _chip(n)),
          ),
        ),
      );
    }
    return Padding(padding: const EdgeInsets.only(top: 6), child: _chip(n));
  }

  Widget _chip(Neo n) {
    final size = (f['size'] as num? ?? 0).toDouble();
    final kb = size < 1048576 ? '${(size / 1024).toStringAsFixed(0)} KB' : '${(size / 1048576).toStringAsFixed(1)} MB';
    return Container(
      constraints: const BoxConstraints(maxWidth: 360),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(10), border: Border.all(color: n.line)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.insert_drive_file_outlined, color: n.mut),
        const SizedBox(width: 8),
        Flexible(child: Text(f['name'] as String? ?? 'tệp', overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
        const SizedBox(width: 8),
        Text(kb, style: TextStyle(color: n.faint, fontSize: 12)),
      ]),
    );
  }
}
