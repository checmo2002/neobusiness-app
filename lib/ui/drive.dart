import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:cross_file/cross_file.dart';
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
import 'drop.dart';

const _maxFile = 50 * 1048576; // máy chủ nhận tối đa 50 MB mỗi tệp
const _gb = 1073741824;
const _warn = Color(0xFFF5B84A);

/// Dung lượng gọn như web: 512 B, 12 KB, 3.4 MB.
String driveSize(num n) => n < 1024
    ? '$n B'
    : n < 1048576
    ? '${(n / 1024).round()} KB'
    : '${(n / 1048576).toStringAsFixed(1)} MB';

/// Dung lượng kho như web: 2 TB, 1.5 GB, còn lại như [driveSize].
String driveGB(num b) {
  const tb = _gb * 1024;
  if (b >= tb) return '${(b / tb).toStringAsFixed(b % tb != 0 ? 1 : 0)} TB';
  if (b >= _gb) return '${(b / _gb).toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')} GB';
  return driveSize(b);
}

/// Tải một tệp lên kho (POST /api/files, thân là nguyên tệp như web), báo tiến độ 0..1.
/// Trả về tệp máy chủ ghi nhận; lỗi (đầy kho, không có quyền…) ném [ApiError] kèm câu tiếng Việt của máy chủ.
Future<Map<String, dynamic>> uploadDriveFile(Api api, String scope, int? folder, String name, List<int> bytes, [void Function(double)? onProgress]) async {
  final uri = api.url('/api/files?scope=${Uri.encodeComponent(scope)}&name=${Uri.encodeComponent(name)}${folder != null ? '&folder=$folder' : ''}');
  final client = HttpClient();
  try {
    final req = await client.postUrl(uri);
    api.authHeaders.forEach(req.headers.set);
    req.headers.set('X-Bex', '1');
    req.headers.contentType = ContentType.binary;
    req.contentLength = bytes.length;
    const chunk = 64 * 1024; // gửi từng mẩu để có thanh tiến độ thật
    for (var i = 0; i < bytes.length; i += chunk) {
      final end = math.min(i + chunk, bytes.length);
      req.add(bytes.sublist(i, end));
      await req.flush();
      onProgress?.call(end / bytes.length);
    }
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    Map? d;
    try {
      d = jsonDecode(body) as Map;
    } catch (_) {}
    if (res.statusCode != 200) throw ApiError(res.statusCode, d?['error'] as String? ?? 'Lỗi tải lên');
    return (d!['file'] as Map).cast<String, dynamic>();
  } on ApiError {
    rethrow;
  } catch (_) {
    throw ApiError(0, 'Mất kết nối');
  } finally {
    client.close();
  }
}

(String, Color) _kind(Map f) {
  final m = (f['mime'] ?? '') as String;
  bool has(String p) => RegExp(p).hasMatch(m);
  if (has('pdf')) return ('PDF', const Color(0xFFE5484D));
  if (has('word|msword')) return ('DOC', const Color(0xFF2F6BFF));
  if (has('sheet|excel|csv')) return ('XLS', const Color(0xFF1F9D55));
  if (has('presentation|powerpoint')) return ('PPT', const Color(0xFFE0884F));
  if (has('zip|rar|7z')) return ('ZIP', const Color(0xFF8B95A5));
  if (has('^video')) return ('VIDEO', const Color(0xFFA35BF0));
  if (has('^audio')) return ('AUDIO', const Color(0xFF14A38B));
  if (has('^text|json')) return ('TXT', const Color(0xFF64748B));
  final ext = ((f['name'] ?? '') as String).split('.').last;
  return (ext.isEmpty ? 'FILE' : ext.substring(0, math.min(4, ext.length)).toUpperCase(), const Color(0xFF64748B));
}

Color _hex(Object? s, Color fallback) => s is String && RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(s) ? Color(int.parse('FF${s.substring(1)}', radix: 16)) : fallback;

// Tên biểu tượng của web (phòng ban / nhóm) -> biểu tượng Material
const _icons = {
  'users': Icons.groups_outlined,
  'star': Icons.star_outline,
  'rocket': Icons.rocket_launch_outlined,
  'bolt': Icons.bolt,
  'lock': Icons.lock_outline,
  'chart': Icons.bar_chart,
  'briefcase': Icons.work_outline,
  'heart': Icons.favorite_border,
  'code': Icons.code,
  'flag': Icons.flag_outlined,
  'megaphone': Icons.campaign_outlined,
  'coin': Icons.paid_outlined,
  'crown': Icons.workspace_premium_outlined,
  'globe': Icons.public,
};

String _day(int ms) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${t.day}/${t.month}/${t.year}';
}

String _safeName(Map f) => (f['name'] as String? ?? 'tep').replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');

/// Tải tệp về thư mục tạm (kèm cookie phiên) rồi mở bằng ứng dụng của máy, như FileView trong chat.
Future<void> _openWithOs(BuildContext context, Store s, Map f) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}${Platform.pathSeparator}${f['id']}_${_safeName(f)}');
    if (!await file.exists()) {
      messenger.showSnackBar(const SnackBar(content: Text('Đang tải tệp…'), duration: Duration(seconds: 1)));
      final r = await http.get(Uri.parse(s.api.abs(f['url'] as String)), headers: s.api.authHeaders);
      if (r.statusCode != 200) throw Exception('${r.statusCode}');
      await file.writeAsBytes(r.bodyBytes);
    }
    if (!await launchUrl(Uri.file(file.path))) throw Exception('không mở được');
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Không mở được tệp: $e')));
  }
}

/// "Tải về": lưu vào thư mục Tải xuống (không ghi đè tệp sẵn có), rồi cho mở.
Future<void> _download(BuildContext context, Store s, Map f) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    Directory? dir;
    try {
      dir = await getDownloadsDirectory();
    } catch (_) {}
    dir ??= await getApplicationDocumentsDirectory();
    final r = await http.get(Uri.parse('${s.api.abs(f['url'] as String)}?dl=1'), headers: s.api.authHeaders);
    if (r.statusCode != 200) throw Exception('${r.statusCode}');
    final name = _safeName(f);
    final dot = name.lastIndexOf('.');
    var file = File('${dir.path}${Platform.pathSeparator}$name');
    for (var i = 1; await file.exists(); i++) {
      file = File('${dir.path}${Platform.pathSeparator}${dot > 0 ? '${name.substring(0, dot)} ($i)${name.substring(dot)}' : '$name ($i)'}');
    }
    await file.writeAsBytes(r.bodyBytes);
    messenger.showSnackBar(
      SnackBar(
        content: Text('Đã tải về ${file.path}'),
        action: SnackBarAction(label: 'Mở', onPressed: () => launchUrl(Uri.file(file.path))),
      ),
    );
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Không tải được tệp: $e')));
  }
}

class _Up {
  _Up(this.name, this.size);
  final String name;
  final int size;
  double progress = 0;
  bool done = false;
  String? err;
}

/// Mục Kho file: kho công ty, phòng ban, nhóm riêng tư, cá nhân và tệp đã gửi trong chat.
class DrivePage extends StatefulWidget {
  const DrivePage(this.store, {super.key});
  final Store store;
  @override
  State<DrivePage> createState() => _DrivePageState();
}

class _DrivePageState extends State<DrivePage> {
  Store get s => widget.store;
  String? _scope;
  int? _folder;
  String _q = '';
  Map<String, dynamic>? _data;
  List<Map<String, dynamic>> _roots = [];
  Map<String, dynamic>? _usage;
  String? _err;
  final _ups = <_Up>[];
  final _qc = TextEditingController();
  Timer? _debounce;
  StreamSubscription? _sub;
  int _modal = 0; // đang mở hộp thoại thì không tự tải lại (giống web)

  static const _chatRoot = {'scope': 'chat', 'kind': 'chat', 'name': 'Tệp đã gửi trong chat'};

  @override
  void initState() {
    super.initState();
    _start();
    _sub = s.events.listen((m) {
      if (m['type'] == 'drive' && m['scope'] == _scope && _modal == 0) _loadDrive();
      if (m['type'] == 'refresh') _start(); // quyền / nhóm đổi: tải lại danh sách kho
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _debounce?.cancel();
    _qc.dispose();
    super.dispose();
  }

  Map<String, dynamic>? _rootOf(String? scope) => scope == 'chat' ? _chatRoot : _roots.where((r) => r['scope'] == scope).firstOrNull;
  bool get _canWrite => _data?['write'] == true && _scope != 'chat';

  void _toast(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _start() async {
    if (!await _loadRoots()) return;
    if (_scope == null || _rootOf(_scope) == null) {
      _scope = (_roots.where((r) => r['kind'] == 'dept' && r['deptId'] == s.me['deptId']).firstOrNull ?? _roots.first)['scope'] as String;
      _folder = null;
    }
    await _loadDrive();
  }

  Future<bool> _loadRoots() async {
    try {
      final r = await s.api.get('/api/drive/roots') as Map;
      _roots = (r['roots'] as List).cast<Map<String, dynamic>>();
      _usage = (r['usage'] as Map?)?.cast<String, dynamic>();
      _err = null;
      if (mounted) setState(() {});
      return true;
    } on ApiError catch (e) {
      if (mounted) setState(() => _err = e.message);
      return false;
    }
  }

  Future<void> _loadDrive() async {
    final sc = _scope;
    if (sc == null) return;
    final qs = Uri(queryParameters: {'scope': sc, if (_folder != null) 'folder': '$_folder', if (_q.isNotEmpty) 'q': _q}).query;
    try {
      final d = await s.api.get('/api/drive?$qs') as Map;
      if (_scope != sc || !mounted) return;
      setState(() => _data = d.cast<String, dynamic>());
    } on ApiError catch (e) {
      if (e.message.contains('thư mục') && _folder != null) {
        _folder = null;
        return _loadDrive();
      }
      _toast(e.message);
    }
  }

  void _pickScope(String scope) {
    setState(() {
      _scope = scope;
      _folder = null;
      _q = '';
      _qc.clear();
    });
    _loadDrive();
  }

  void _openFolder(int? id) {
    _folder = id;
    _q = '';
    _qc.clear();
    _loadDrive();
  }

  Future<T?> _dialog<T>(WidgetBuilder b) async {
    _modal++;
    try {
      return await showDialog<T>(context: context, builder: b);
    } finally {
      _modal--;
    }
  }

  Future<void> _call(Future<void> Function() f) async {
    try {
      await f();
    } on ApiError catch (e) {
      _toast(e.message);
    }
  }

  // ---------------------------------------------------------------- thao tác
  Future<void> _mkdir() async {
    final name = await _dialog<String>((_) => _AskText('Thư mục mới', 'Tên thư mục', '', icon: Icons.create_new_folder_outlined, ok: 'Tạo'));
    if (name == null) return;
    await _call(() async {
      await s.api.post('/api/drive/folders', {'scope': _scope, 'parentId': _folder, 'name': name});
      await _loadDrive();
    });
  }

  Future<void> _renameFile(Map f) async {
    final name = await _dialog<String>((_) => _AskText('Đổi tên tệp', 'Tên mới', f['name'] as String, icon: Icons.edit_outlined, keepExt: true));
    if (name == null || name == f['name']) return;
    await _call(() async {
      await s.api.post('/api/drive/files/${f['id']}/rename', {'name': name});
      await _loadDrive();
    });
  }

  Future<void> _renameFolder(Map f) async {
    final name = await _dialog<String>((_) => _AskText('Đổi tên thư mục', 'Tên mới', f['name'] as String, icon: Icons.edit_outlined));
    if (name == null || name == f['name']) return;
    await _call(() async {
      await s.api.post('/api/drive/folders/${f['id']}/rename', {'name': name});
      await _loadDrive();
    });
  }

  Future<void> _delete(Map f, {required bool folder}) async {
    final n = context.neo;
    final ok = await _dialog<bool>(
      (c) => AlertDialog(
        title: Text(folder ? 'Xoá thư mục "${f['name']}"?' : 'Xoá tệp "${f['name']}"?'),
        content: Text(folder ? 'Thư mục và mọi tệp bên trong sẽ bị xoá.' : 'Tệp sẽ bị xoá vĩnh viễn.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Huỷ')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: n.bad),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Xoá'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _call(() async {
      final r = await s.api.post(folder ? '/api/drive/folders/${f['id']}/delete' : '/api/drive/files/${f['id']}/delete') as Map;
      final cnt = (r['files'] ?? 0) as int;
      _toast(folder ? 'Đã xoá thư mục${cnt > 0 ? ' và $cnt tệp' : ''}' : 'Đã xoá tệp');
      await _loadDrive();
      await _loadRoots();
    });
  }

  Future<void> _move(Map f) async {
    final all = ((_data?['allFolders'] ?? []) as List).cast<Map<String, dynamic>>();
    // -1 = thư mục gốc (null là đóng hộp thoại)
    final to = await _dialog<int>((_) => _MoveDialog(file: f, rootName: (_rootOf(_scope)?['name'] ?? '') as String, all: all));
    if (to == null) return;
    await _call(() async {
      await s.api.post('/api/drive/files/${f['id']}/move', {'folderId': to < 0 ? null : to});
      _toast('Đã chuyển tệp');
      await _loadDrive();
    });
  }

  Future<void> _pickUpload() async {
    if (!_canWrite) return _toast('Bạn không tải tệp lên kho này được');
    final picked = await FilePicker.pickFiles();
    if (picked.isNotEmpty) await _upload([for (final f in picked) f.xFile]);
  }

  /// Tải các tệp (chọn hoặc kéo thả vào) lên kho / thư mục đang mở (driveUpload của web).
  Future<void> _upload(List<XFile> picked) async {
    if (!_canWrite) return _toast('Bạn không tải tệp lên kho này được');
    final sc = _scope!;
    final fo = _folder;
    final batch = <(_Up, XFile)>[];
    for (final f in picked) {
      final size = await f.length();
      if (size > _maxFile) {
        _toast('"${f.name}" lớn hơn 50 MB');
        continue;
      }
      batch.add((_Up(f.name, size), f));
    }
    if (batch.isEmpty) return;
    setState(() => _ups.addAll(batch.map((b) => b.$1)));
    for (final (p, f) in batch) {
      try {
        await uploadDriveFile(s.api, sc, fo, f.name, await f.readAsBytes(), (v) {
          if ((v * 100).round() != (p.progress * 100).round() && mounted) setState(() => p.progress = v);
        });
        p.done = true;
      } on ApiError catch (e) {
        p.err = e.message;
      } catch (_) {
        p.err = 'Không đọc được tệp';
      }
      if (mounted) setState(() {});
    }
    final errs = batch.where((b) => b.$1.err != null);
    _toast(errs.isNotEmpty ? errs.first.$1.err! : 'Đã tải lên ${batch.length} tệp');
    if (_scope == sc) _loadDrive();
    _loadRoots();
    Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _ups.removeWhere((p) => batch.any((b) => b.$1 == p)));
    });
  }

  void _preview(Map f) {
    final list = ((_data?['files'] ?? []) as List).cast<Map<String, dynamic>>();
    final i = list.indexWhere((x) => x['id'] == f['id']);
    if (i < 0) return;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => _Preview(s, list, i)));
  }

  // ---------------------------------------------------------------- giao diện
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 760;
        final header = Padding(
          padding: EdgeInsets.fromLTRB(wide ? 20 : 12, 14, 20, 10),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: n.acc.withValues(alpha: .14), borderRadius: BorderRadius.circular(10)),
                child: Icon(Icons.folder_outlined, color: n.acc, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Kho file', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                    Text(
                      'Tài liệu của công ty, phòng ban, nhóm và của riêng bạn',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: n.mut, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
        final Widget body;
        if (_roots.isEmpty) {
          body = Center(
            child: _err != null ? Text(_err!, style: TextStyle(color: n.bad)) : const CircularProgressIndicator(),
          );
        } else if (wide) {
          body = Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(width: 250, child: _side()),
              VerticalDivider(width: 1, color: n.line),
              Expanded(child: _main(true)),
            ],
          );
        } else {
          body = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 52,
                child: ScrollConfiguration(
                  behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.all(8),
                    children: [for (final r in _allRoots()) Padding(padding: const EdgeInsets.only(right: 6), child: _rootBtn(r, compact: true))],
                  ),
                ),
              ),
              Divider(height: 1, color: n.line),
              Expanded(child: _main(false)),
            ],
          );
        }
        return Stack(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                header,
                Divider(height: 1, color: n.line),
                Expanded(child: DropZone(enabled: _canWrite, label: 'Thả tệp vào đây để tải lên', onFiles: _upload, child: body)),
              ],
            ),
            if (_ups.isNotEmpty)
              Positioned(
                right: wide ? 24 : 12,
                left: wide ? null : 12,
                bottom: wide ? 24 : 12,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: c.maxHeight * .5),
                  child: SizedBox(width: wide ? 320 : null, child: _upsPanel()),
                ),
              ),
          ],
        );
      },
    );
  }

  List<Map<String, dynamic>> _allRoots() => [..._roots, _chatRoot];

  Widget _side() {
    final n = context.neo;
    final u = _usage;
    final groups = [('Công ty', 'company'), ('Phòng ban', 'dept'), ('Nhóm riêng tư', 'team'), ('Cá nhân', 'me'), ('Khác', 'chat')];
    return ColoredBox(
      color: n.side,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
              children: [
                for (final g in groups)
                  if (_allRoots().any((r) => r['kind'] == g.$2)) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
                      child: Text(
                        g.$1.toUpperCase(),
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .5, color: n.faint),
                      ),
                    ),
                    for (final r in _allRoots().where((r) => r['kind'] == g.$2)) _rootBtn(r),
                  ],
              ],
            ),
          ),
          if (u != null) Padding(padding: const EdgeInsets.fromLTRB(10, 0, 10, 14), child: _quota(u)),
        ],
      ),
    );
  }

  Widget _quota(Map u) {
    final n = context.neo;
    final used = u['used'] as num, quota = u['quota'] as num;
    final pct = quota > 0 ? math.min(100.0, used / quota * 100) : 0.0;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: driveGB(used),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                TextSpan(text: ' / ${driveGB(quota)}'),
              ],
            ),
            style: const TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: Container(
              height: 6,
              color: n.tx.withValues(alpha: .1),
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: math.max(pct, 1.5) / 100,
                child: DecoratedBox(
                  decoration: BoxDecoration(gradient: LinearGradient(colors: pct > 90 ? [_warn, n.bad] : [n.acc, const Color(0xFF22C3E6)])),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text('Dung lượng gói ${u['plan']} · dùng chung cả công ty', style: TextStyle(color: n.faint, fontSize: 11)),
          if (s.me['isAdmin'] == true && pct > 70)
            TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 28), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
              onPressed: () => s.go('plan'),
              child: const Text('Nâng gói để thêm dung lượng'),
            ),
        ],
      ),
    );
  }

  Widget _rootIcon(Map r) {
    final n = context.neo;
    final (Color c, IconData i) = switch (r['kind']) {
      'company' => (n.acc, Icons.public),
      'dept' => (() {
        final d = s.departments.where((d) => d['id'] == r['deptId']).firstOrNull ?? const {};
        return (_hex(d['color'], const Color(0xFF64748B)), _icons[d['icon']] ?? Icons.groups_outlined);
      })(),
      'team' => (_hex(r['color'], const Color(0xFF7C5CFF)), _icons[r['icon']] ?? Icons.groups_outlined),
      'me' => (const Color(0xFF14A38B), Icons.lock_outline),
      _ => (const Color(0xFFE0884F), Icons.chat_bubble_outline),
    };
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(7)),
      child: Icon(i, size: 15, color: Colors.white),
    );
  }

  Widget _rootBtn(Map r, {bool compact = false}) {
    final n = context.neo;
    final on = _scope == r['scope'];
    final name = Text(
      r['name'] as String,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 14, color: on ? n.tx : n.mut, fontWeight: on ? FontWeight.w600 : FontWeight.w400),
    );
    final count = (r['count'] ?? 0) as int;
    return Material(
      color: on ? n.acc.withValues(alpha: .16) : Colors.transparent,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: () => _pickScope(r['scope'] as String),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          child: Row(
            mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
            children: [
              _rootIcon(r),
              const SizedBox(width: 9),
              compact ? name : Expanded(child: name),
              if (r['emergency'] == true)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Icon(Icons.visibility_outlined, size: 13, color: n.bad),
                )
              else if (!compact && count > 0)
                Text('$count', style: TextStyle(fontSize: 11, color: n.faint)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _main(bool wide) {
    final n = context.neo;
    final d = _data;
    if (d == null) return const Center(child: CircularProgressIndicator());
    final r = _rootOf(_scope) ?? const {};
    final folders = (d['folders'] as List).cast<Map<String, dynamic>>();
    final files = (d['files'] as List).cast<Map<String, dynamic>>();
    final empty = folders.isEmpty && files.isEmpty;

    final crumbs = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _crumb((r['name'] ?? '') as String, null, last: (d['crumbs'] as List).isEmpty),
        for (final (i, c) in (d['crumbs'] as List).cast<Map>().indexed) ...[
          Icon(Icons.chevron_right, size: 16, color: n.faint),
          _crumb(c['name'] as String, c['id'] as int, last: i == (d['crumbs'] as List).length - 1),
        ],
      ],
    );
    final search = TextField(
      controller: _qc,
      decoration: const InputDecoration(hintText: 'Tìm trong kho này', prefixIcon: Icon(Icons.search, size: 18), isDense: true),
      onChanged: (v) {
        _debounce?.cancel();
        _debounce = Timer(const Duration(milliseconds: 300), () {
          _q = v.trim();
          _loadDrive();
        });
      },
    );
    final buttons = [
      OutlinedButton.icon(onPressed: _mkdir, icon: const Icon(Icons.create_new_folder_outlined, size: 18), label: const Text('Thư mục mới')),
      FilledButton.icon(onPressed: _pickUpload, icon: const Icon(Icons.upload, size: 18), label: const Text('Tải lên')),
    ];
    // một hàng khi đủ chỗ cho đường dẫn + ô tìm + hai nút, không thì xếp dọc
    final bar = LayoutBuilder(
      builder: (context, bc) => bc.maxWidth >= 720
          ? Row(
              children: [
                Expanded(child: crumbs),
                const SizedBox(width: 8),
                SizedBox(width: 240, child: search),
                if (_canWrite)
                  for (final b in buttons) Padding(padding: const EdgeInsets.only(left: 8), child: b),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                crumbs,
                const SizedBox(height: 8),
                search,
                if (_canWrite)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(spacing: 8, runSpacing: 8, children: buttons),
                  ),
              ],
            ),
    );

    return RefreshIndicator(
      onRefresh: _loadDrive,
      child: ListView(
        padding: wide ? const EdgeInsets.fromLTRB(24, 16, 24, 40) : const EdgeInsets.fromLTRB(12, 14, 12, 30),
        children: [
          bar,
          const SizedBox(height: 14),
          if (r['emergency'] == true)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Color.alphaBlend(n.bad.withValues(alpha: .12), n.card2),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: n.bad.withValues(alpha: .35)),
              ),
              child: Row(
                children: [
                  Icon(Icons.visibility_outlined, size: 16, color: n.bad),
                  const SizedBox(width: 10),
                  const Expanded(child: Text('Truy cập khẩn cấp: bạn chỉ xem và tải về được.', style: TextStyle(fontSize: 13))),
                ],
              ),
            ),
          if (d['searching'] == true)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('Kết quả tìm "$_q" trong toàn bộ kho', style: TextStyle(color: n.mut)),
            ),
          if (empty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 70, horizontal: 20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: n.line, width: 2),
              ),
              child: Column(
                children: [
                  Icon(_q.isNotEmpty ? Icons.search : Icons.folder_outlined, size: 44, color: n.faint.withValues(alpha: .6)),
                  const SizedBox(height: 6),
                  Text(
                    _q.isNotEmpty
                        ? 'Không tìm thấy tệp nào.'
                        : _scope == 'chat'
                        ? 'Chưa có tệp nào được gửi trong các kênh bạn xem được.'
                        : _canWrite
                        ? 'Thư mục trống. Bấm Tải lên để thêm tệp.'
                        : 'Thư mục trống.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: n.faint),
                  ),
                ],
              ),
            )
          else
            // bảng đủ cột chỉ khi đủ rộng (cột cố định ~560px + tên), không thì gọn như điện thoại
            LayoutBuilder(
              builder: (context, lc) {
                final cols = wide && lc.maxWidth >= 760;
                return Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: n.card,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: n.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (cols)
                        Container(
                          height: 36,
                          color: n.card2,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: _cols(
                            const Text('TÊN'),
                            Text(_scope == 'chat' ? 'GỬI Ở' : 'NGƯỜI TẢI LÊN'),
                            const Text('NGÀY'),
                            const Text('DUNG LƯỢNG', textAlign: TextAlign.right),
                            const SizedBox(),
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .5, color: n.faint),
                          ),
                        ),
                      for (final f in folders) _folderRow(f, cols),
                      for (final f in files) _fileRow(f, cols),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _crumb(String name, int? id, {required bool last}) {
    final n = context.neo;
    return TextButton(
      style: TextButton.styleFrom(
        foregroundColor: last ? n.tx : n.mut,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        minimumSize: const Size(0, 32),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
      onPressed: () => _openFolder(id),
      child: Text(name),
    );
  }

  // Cột như bảng của web: Tên | Người tải lên | Ngày | Dung lượng | nút
  Widget _cols(Widget name, Widget who, Widget date, Widget size, Widget act, {TextStyle? style}) => DefaultTextStyle.merge(
    style: style,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    child: Row(
      children: [
        Expanded(child: name),
        const SizedBox(width: 10),
        SizedBox(width: 170, child: who),
        const SizedBox(width: 10),
        SizedBox(width: 100, child: date),
        const SizedBox(width: 10),
        SizedBox(width: 104, child: size),
        const SizedBox(width: 10),
        SizedBox(
          width: 164, // đủ 4 nút (tải, đổi tên, chuyển, xoá) cho tệp của mình
          child: Align(alignment: Alignment.centerRight, child: act),
        ),
      ],
    ),
  );

  Widget _row(
    bool wide, {
    required Widget lead,
    required String name,
    required String sub,
    required VoidCallback onTap,
    required Widget who,
    required String date,
    required String size,
    required List<(IconData, String, VoidCallback, bool)> acts,
  }) {
    final n = context.neo;
    final nameCell = InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            lead,
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Tooltip(
                    message: name,
                    waitDuration: const Duration(milliseconds: 600),
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: n.tx),
                    ),
                  ),
                  if (!wide)
                    Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: n.faint),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    final cell = TextStyle(fontSize: 13, color: n.mut);
    final Widget act = wide
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final a in acts)
                IconButton(
                  tooltip: a.$2,
                  visualDensity: VisualDensity.compact,
                  iconSize: 17,
                  constraints: const BoxConstraints.tightFor(width: 32, height: 32),
                  padding: EdgeInsets.zero,
                  color: a.$4 ? n.bad : n.mut,
                  onPressed: a.$3,
                  icon: Icon(a.$1),
                ),
            ],
          )
        : acts.isEmpty
        ? const SizedBox()
        : PopupMenuButton<int>(
            tooltip: 'Thao tác',
            icon: Icon(Icons.more_vert, color: n.mut),
            onSelected: (i) => acts[i].$3(),
            itemBuilder: (_) => [
              for (final (i, a) in acts.indexed)
                PopupMenuItem(
                  value: i,
                  child: Row(
                    children: [
                      Icon(a.$1, size: 18, color: a.$4 ? n.bad : null),
                      const SizedBox(width: 10),
                      Text(a.$2, style: TextStyle(color: a.$4 ? n.bad : null)),
                    ],
                  ),
                ),
            ],
          );
    return Container(
      constraints: const BoxConstraints(minHeight: 50),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: n.line.withValues(alpha: .6))),
      ),
      child: wide
          ? _cols(nameCell, who, Text(date), Text(size, textAlign: TextAlign.right), act, style: cell)
          : Row(
              children: [
                Expanded(child: nameCell),
                act,
              ],
            ),
    );
  }

  Widget _folderRow(Map<String, dynamic> f, bool wide) {
    final d = _data!;
    final can = d['write'] == true && (d['manage'] == true || f['userId'] == s.myId);
    final who = s.userById(f['userId'] as int).name;
    return _row(
      wide,
      lead: const SizedBox(width: 34, height: 34, child: Icon(Icons.folder, size: 28, color: Color(0xFFE8A93B))),
      name: f['name'] as String,
      sub: '$who · ${_day(f['at'] as int)}',
      onTap: () => _openFolder(f['id'] as int),
      who: Text(who),
      date: _day(f['at'] as int),
      size: '—',
      acts: [
        if (can) ...[(Icons.edit_outlined, 'Đổi tên', () => _renameFolder(f), false), (Icons.delete_outline, 'Xoá thư mục', () => _delete(f, folder: true), true)],
      ],
    );
  }

  Widget _fileRow(Map<String, dynamic> f, bool wide) {
    final n = context.neo;
    final d = _data!;
    final can = d['write'] == true && (d['manage'] == true || f['userId'] == s.myId) && _scope != 'chat';
    final where = f['where'] as Map?;
    final uploader = s.userById(f['userId'] as int).name;
    final (k, c) = _kind(f);
    final badge = Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(5)),
        child: Text(
          k,
          maxLines: 1,
          style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800),
        ),
      ),
    );
    final lead = f['image'] == true
        ? ClipRRect(
            borderRadius: BorderRadius.circular(7),
            child: Container(
              width: 34,
              height: 34,
              color: n.card2,
              child: Image.network(s.api.abs(f['url'] as String), headers: s.api.authHeaders, fit: BoxFit.cover, cacheWidth: 96, errorBuilder: (_, _, _) => badge),
            ),
          )
        : badge;
    final size = driveSize(f['size'] as num);
    return _row(
      wide,
      lead: lead,
      name: f['name'] as String,
      sub: '${where != null ? '#${where['name']}' : uploader} · ${_day(f['at'] as int)} · $size',
      onTap: () => _preview(f),
      who: where != null
          ? Align(
              alignment: Alignment.centerLeft,
              child: InkWell(
                onTap: () {
                  s.go('chat');
                  s.open('c:${where['channelId']}');
                },
                child: Text(
                  '#${where['name']}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: n.acct, fontWeight: FontWeight.w600),
                ),
              ),
            )
          : Text(uploader),
      date: _day(f['at'] as int),
      size: size,
      acts: [
        (Icons.download_outlined, 'Tải về', () => _download(context, s, f), false),
        if (can) ...[
          (Icons.edit_outlined, 'Đổi tên', () => _renameFile(f), false),
          (Icons.drive_file_move_outline, 'Chuyển thư mục', () => _move(f), false),
          (Icons.delete_outline, 'Xoá', () => _delete(f, folder: false), true),
        ],
      ],
    );
  }

  Widget _upsPanel() {
    final n = context.neo;
    final done = _ups.where((p) => p.done || p.err != null).length;
    return Material(
      color: n.card,
      elevation: 12,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: n.line),
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(10),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 2, 4, 6),
              child: Text(done < _ups.length ? 'Đang tải lên $done/${_ups.length}' : 'Xong ${_ups.length} tệp', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
            ),
            for (final p in _ups)
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: n.card2,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.err != null ? n.bad.withValues(alpha: .5) : n.line),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                          ),
                          Text(
                            p.err ?? (p.done ? 'Đã tải lên · ${driveSize(p.size)}' : '${(p.progress * 100).round()}% · ${driveSize(p.size)}'),
                            style: TextStyle(fontSize: 12, color: p.err != null ? n.bad : n.faint),
                          ),
                          if (!p.done && p.err == null)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: LinearProgressIndicator(value: p.progress, minHeight: 3, color: n.acc, backgroundColor: n.line, borderRadius: BorderRadius.circular(2)),
                            ),
                        ],
                      ),
                    ),
                    if (p.done)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Icon(Icons.check, size: 16, color: n.good),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Hộp nhập một dòng (như askText của web): chọn sẵn phần tên, giữ đuôi tệp khi đổi tên.
class _AskText extends StatefulWidget {
  const _AskText(this.title, this.label, this.value, {required this.icon, this.ok = 'Lưu', this.keepExt = false});
  final String title, label, value, ok;
  final IconData icon;
  final bool keepExt;
  @override
  State<_AskText> createState() => _AskTextState();
}

class _AskTextState extends State<_AskText> {
  late final _c = TextEditingController(text: widget.value);

  @override
  void initState() {
    super.initState();
    final dot = widget.value.lastIndexOf('.');
    _c.selection = TextSelection(baseOffset: 0, extentOffset: widget.keepExt && dot > 0 ? dot : widget.value.length);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _ok() {
    final v = _c.text.trim();
    if (v.isNotEmpty) Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Row(
      children: [
        Icon(widget.icon, size: 20),
        const SizedBox(width: 8),
        Expanded(child: Text(widget.title)),
      ],
    ),
    content: SizedBox(
      width: 400,
      child: TextField(
        controller: _c,
        autofocus: true,
        inputFormatters: [LengthLimitingTextInputFormatter(180)],
        decoration: InputDecoration(labelText: widget.label),
        onSubmitted: (_) => _ok(),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
      FilledButton(onPressed: _ok, child: Text(widget.ok)),
    ],
  );
}

/// Chọn thư mục đích (cây thư mục của kho). Trả về id thư mục, -1 là thư mục gốc.
class _MoveDialog extends StatelessWidget {
  const _MoveDialog({required this.file, required this.rootName, required this.all});
  final Map file;
  final String rootName;
  final List<Map<String, dynamic>> all;

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    Widget row(int id, int lvl, Widget label, bool on) => Material(
      color: on ? n.acc.withValues(alpha: .14) : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => Navigator.pop(context, id),
        child: Padding(
          padding: EdgeInsets.fromLTRB(12.0 + lvl * 20, 9, 12, 9),
          child: Row(
            children: [
              Icon(Icons.folder_outlined, size: 18, color: n.mut),
              const SizedBox(width: 8),
              Expanded(child: label),
            ],
          ),
        ),
      ),
    );
    List<Widget> tree(int? pid, int lvl) => [
      for (final x in all.where((x) => x['parentId'] == pid)) ...[
        row(x['id'] as int, lvl, Text(x['name'] as String, maxLines: 1, overflow: TextOverflow.ellipsis), file['folderId'] == x['id']),
        ...tree(x['id'] as int, lvl + 1),
      ],
    ];
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.drive_file_move_outline, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text('Chuyển "${file['name']}"', maxLines: 2, overflow: TextOverflow.ellipsis)),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: ListView(
          shrinkWrap: true,
          children: [
            row(
              -1,
              0,
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: rootName,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const TextSpan(text: ' (thư mục gốc)'),
                  ],
                ),
              ),
              file['folderId'] == null,
            ),
            ...tree(null, 1),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ'))],
    );
  }
}

/// Xem trước tệp toàn màn hình: ảnh và văn bản xem ngay trong app, loại khác mở bằng ứng dụng của máy.
/// ← → chuyển tệp, Esc đóng (giống web).
class _Preview extends StatefulWidget {
  const _Preview(this.s, this.list, this.start);
  final Store s;
  final List<Map<String, dynamic>> list;
  final int start;
  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  late int _i = widget.start;
  final _text = <String, Future<String>>{};

  void _go(int d) => setState(() => _i = (_i + d + widget.list.length) % widget.list.length);

  Future<String> _loadText(Map f) async {
    final r = await http.get(Uri.parse(widget.s.api.abs(f['url'] as String)), headers: widget.s.api.authHeaders);
    if (r.statusCode != 200) throw Exception('${r.statusCode}');
    return utf8.decode(r.bodyBytes, allowMalformed: true);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final list = widget.list;
    final f = list[_i];
    final mime = (f['mime'] ?? '') as String;
    final t = DateTime.fromMillisecondsSinceEpoch(f['at'] as int);
    const white60 = Color(0x99FFFFFF);
    final Widget body;
    if (f['image'] == true) {
      body = InteractiveViewer(
        key: ValueKey(f['id']),
        maxScale: 6,
        child: Center(child: Image.network(s.api.abs(f['url'] as String), headers: s.api.authHeaders)),
      );
    } else if (mime.startsWith('text/plain')) {
      body = FutureBuilder<String>(
        future: _text[f['id'] as String] ??= _loadText(f),
        builder: (_, snap) => snap.hasData
            ? Container(
                margin: const EdgeInsets.all(20),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
                child: SingleChildScrollView(
                  child: SelectableText(
                    snap.data!,
                    style: const TextStyle(color: Colors.black, fontFamily: 'monospace', fontSize: 13),
                  ),
                ),
              )
            : Center(
                child: snap.hasError ? const Text('Không tải được tệp', style: TextStyle(color: white60)) : const CircularProgressIndicator(),
              ),
      );
    } else {
      final (k, c) = _kind(f);
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              constraints: const BoxConstraints(minWidth: 80),
              height: 70,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(10)),
              child: Text(
                k,
                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Mở tệp này bằng ứng dụng trên máy để xem.',
              textAlign: TextAlign.center,
              style: TextStyle(color: white60),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(onPressed: () => _openWithOs(context, s, f), icon: const Icon(Icons.open_in_new, size: 18), label: const Text('Mở bằng ứng dụng')),
          ],
        ),
      );
    }
    final many = list.length > 1;
    Widget nav(IconData i, int d, String label) => IconButton(
      tooltip: label,
      iconSize: 30,
      style: IconButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: .1), foregroundColor: Colors.white),
      onPressed: () => _go(d),
      icon: Icon(i),
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.pop(context),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _go(1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _go(-1),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: const Color(0xEB04060A),
          body: SafeArea(
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 10, 10, 10),
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: Color(0x14FFFFFF))),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              f['name'] as String,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                            ),
                            Text(
                              '${driveSize(f['size'] as num)} · ${s.userById(f['userId'] as int).name} · ${hhmm(t)} ${t.day}/${t.month}/${t.year}${many ? ' · ${_i + 1}/${list.length}' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: white60, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(foregroundColor: Colors.white),
                        onPressed: () => _download(context, s, f),
                        icon: const Icon(Icons.download_outlined, size: 18),
                        label: const Text('Tải về'),
                      ),
                      IconButton(tooltip: 'Đóng', color: Colors.white, onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
                    ],
                  ),
                ),
                Expanded(
                  child: Row(
                    children: [
                      if (many) Padding(padding: const EdgeInsets.all(8), child: nav(Icons.chevron_left, -1, 'Tệp trước')),
                      Expanded(child: body),
                      if (many) Padding(padding: const EdgeInsets.all(8), child: nav(Icons.chevron_right, 1, 'Tệp sau')),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
