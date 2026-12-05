import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart';
import 'daily_kit.dart';
import 'icon_paths.dart';
import 'icons.dart';
import 'drop.dart';

const _maxFile = 50 * 1048576; // máy chủ nhận tối đa 50 MB mỗi tệp
const _gb = 1073741824;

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
    _sureT?.cancel();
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

  Future<T?> _dialog<T>(Future<T?> Function() open) async {
    _modal++;
    try {
      return await open();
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
    final name = await _dialog<String>(() => askText(context, title: 'Thư mục mới', icon: 'folderPlus', label: 'Tên thư mục', ok: 'Tạo'));
    if (name == null) return;
    await _call(() async {
      await s.api.post('/api/drive/folders', {'scope': _scope, 'parentId': _folder, 'name': name});
      await _loadDrive();
    });
  }

  Future<void> _renameFile(Map f) async {
    final name = await _dialog<String>(() => askText(context, title: 'Đổi tên tệp', icon: 'edit', label: 'Tên mới', value: f['name'] as String, keepExt: true));
    if (name == null || name == f['name']) return;
    await _call(() async {
      await s.api.post('/api/drive/files/${f['id']}/rename', {'name': name});
      await _loadDrive();
    });
  }

  Future<void> _renameFolder(Map f) async {
    final name = await _dialog<String>(() => askText(context, title: 'Đổi tên thư mục', icon: 'edit', label: 'Tên mới', value: f['name'] as String));
    if (name == null || name == f['name']) return;
    await _call(() async {
      await s.api.post('/api/drive/folders/${f['id']}/rename', {'name': name});
      await _loadDrive();
    });
  }

  // Xoá bấm hai lần như web: lần đầu nút đỏ lên + câu nhắc, 3 giây không bấm lại thì thôi.
  String? _sure;
  Timer? _sureT;
  Future<void> _delete(Map f, {required bool folder}) async {
    final key = '${folder ? 'd' : 'f'}${f['id']}';
    if (_sure != key) {
      setState(() => _sure = key);
      _toast(folder ? 'Bấm lần nữa để xoá thư mục và mọi tệp bên trong' : 'Bấm lần nữa để xoá tệp vĩnh viễn');
      _sureT?.cancel();
      _sureT = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _sure = null);
      });
      return;
    }
    setState(() => _sure = null);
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
    final to = await _dialog<int>(
      () => showWebModal<int>(
        context,
        builder: (_) => _MoveDialog(file: f, rootName: (_rootOf(_scope)?['name'] ?? '') as String, all: all),
      ),
    );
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
    Navigator.of(context).push(
      PageRouteBuilder(
        opaque: false,
        pageBuilder: (_, _, _) => _Preview(s, list, i),
        transitionsBuilder: (_, a, _, c) => FadeTransition(opacity: a, child: c),
      ),
    );
  }

  // ---------------------------------------------------------------- giao diện
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final phone = isPhone(context);
    final Widget body;
    if (_roots.isEmpty) {
      body = webEmpty(context, _err ?? 'Đang tải…');
    } else if (!phone) {
      body = Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 250,
            decoration: BoxDecoration(
              border: Border(right: BorderSide(color: n.line)),
            ),
            child: _side(),
          ),
          Expanded(child: _main(true)),
        ],
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 54,
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: n.line)),
            ),
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.all(8),
                children: [for (final r in _allRoots()) Padding(padding: const EdgeInsets.only(right: 6), child: _rootBtn(r, compact: true))],
              ),
            ),
          ),
          Expanded(child: _main(false)),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, c) => Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TopBar(s, 'Kho file', sub: 'Tài liệu của công ty, phòng ban, nhóm và của riêng bạn', icon: 'folder'),
              Expanded(
                child: DropZone(enabled: _canWrite, label: 'Thả tệp vào đây để tải lên', onFiles: _upload, child: body),
              ),
            ],
          ),
          if (_ups.isNotEmpty)
            Positioned(
              right: phone ? 12 : 24,
              left: phone ? 12 : null,
              bottom: phone ? 12 : 24,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: c.maxHeight * .5),
                child: SizedBox(width: phone ? null : 320, child: _upsPanel()),
              ),
            ),
        ],
      ),
    );
  }

  List<Map<String, dynamic>> _allRoots() => [..._roots, _chatRoot];

  /// nav.dv-side: các kho theo nhóm, dung lượng ở đáy.
  Widget _side() {
    final n = context.neo;
    final u = _usage;
    final groups = [('Công ty', 'company'), ('Phòng ban', 'dept'), ('Nhóm riêng tư', 'team'), ('Cá nhân', 'me'), ('Khác', 'chat')];
    return LayoutBuilder(
      builder: (context, c) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 14),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: c.maxHeight - 24),
          child: IntrinsicHeight(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final g in groups)
                  if (_allRoots().any((r) => r['kind'] == g.$2)) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 14, 8, 6),
                      child: Text(
                        g.$1.toUpperCase(),
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: .66, color: n.faint),
                      ),
                    ),
                    for (final r in _allRoots().where((r) => r['kind'] == g.$2)) _rootBtn(r),
                  ],
                const Spacer(),
                if (u != null) Padding(padding: const EdgeInsets.only(top: 12), child: _quota(u)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// .dv-quota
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
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(text: ' / ${driveGB(quota)}'),
              ],
            ),
            style: TextStyle(fontSize: 13, color: n.tx),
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
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3),
                    gradient: LinearGradient(colors: pct > 90 ? [n.warn, n.bad] : [n.acc, const Color(0xFF22C3E6)]),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text('Dung lượng gói ${u['plan']} · dùng chung cả công ty', style: TextStyle(color: n.faint, fontSize: 11)),
          if (s.me['isAdmin'] == true && pct > 70)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: GestureDetector(
                onTap: () => s.go('plan'),
                child: Text(
                  'Nâng gói để thêm dung lượng',
                  style: TextStyle(color: n.acct, fontWeight: FontWeight.w700, decoration: TextDecoration.underline, decorationColor: n.acct, fontSize: 13),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// .dv-ri: ô 24px bo 30%, biểu tượng trắng 16.
  Widget _rootIcon(Map r) {
    final n = context.neo;
    final (Color c, String i) = switch (r['kind']) {
      'company' => (n.acc, 'globe'),
      'dept' => (() {
        final d = s.departments.where((d) => d['id'] == r['deptId']).firstOrNull ?? const {};
        return (_hex(d['color'], const Color(0xFF64748B)), (d['icon'] as String?) ?? 'users');
      })(),
      'team' => (_hex(r['color'], const Color(0xFF7C5CFF)), (r['icon'] as String?) ?? 'users'),
      'me' => (const Color(0xFF14A38B), 'lock'),
      _ => (const Color(0xFFE0884F), 'chat'),
    };
    return Container(
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(7.2)),
      child: NeoIcon(i, size: 16, color: Colors.white),
    );
  }

  /// .dv-root
  Widget _rootBtn(Map r, {bool compact = false}) {
    final n = context.neo;
    final on = _scope == r['scope'];
    final count = (r['count'] ?? 0) as int;
    return _Hover(
      builder: (h) {
        final name = Text(
          r['name'] as String,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 14, color: on || h ? n.tx : n.mut, fontWeight: on ? FontWeight.w600 : FontWeight.w400),
        );
        return GestureDetector(
          onTap: () => _pickScope(r['scope'] as String),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            decoration: BoxDecoration(color: on ? n.acc.withValues(alpha: .16) : (h ? n.card2 : null), borderRadius: BorderRadius.circular(9)),
            child: Row(
              mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
              children: [
                _rootIcon(r),
                const SizedBox(width: 9),
                compact ? name : Expanded(child: name),
                if (r['emergency'] == true)
                  Container(
                    margin: const EdgeInsets.only(left: 9),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(color: n.bad.withValues(alpha: .18), borderRadius: BorderRadius.circular(6)),
                    child: NeoIcon('eye', size: 11, color: n.bad),
                  )
                else if (!compact && count > 0)
                  Padding(
                    padding: const EdgeInsets.only(left: 9),
                    child: Text('$count', style: TextStyle(fontSize: 11, color: n.faint)),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// section.dv-main
  Widget _main(bool wide) {
    final n = context.neo;
    final d = _data;
    if (d == null) return webEmpty(context, 'Đang tải…');
    final r = _rootOf(_scope) ?? const {};
    final folders = (d['folders'] as List).cast<Map<String, dynamic>>();
    final files = (d['files'] as List).cast<Map<String, dynamic>>();
    final empty = folders.isEmpty && files.isEmpty;
    final cr = (d['crumbs'] as List).cast<Map>();
    final crumbs = Wrap(
      spacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _crumb((r['name'] ?? '') as String, null, last: cr.isEmpty),
        for (final (i, c) in cr.indexed) ...[NeoIcon('chevR', size: 14, color: n.faint), _crumb(c['name'] as String, c['id'] as int, last: i == cr.length - 1)],
      ],
    );
    final search = WSearch(
      controller: _qc,
      hint: 'Tìm trong kho này',
      onChanged: (v) {
        _debounce?.cancel();
        _debounce = Timer(const Duration(milliseconds: 300), () {
          _q = v.trim();
          _loadDrive();
        });
      },
    );
    final buttons = [Btn('Thư mục mới', icon: 'folderPlus', onTap: _mkdir), Btn.primary('Tải lên', icon: 'upload', onTap: _pickUpload)];
    final bar = Padding(
      padding: const EdgeInsets.only(bottom: 14),
      // .dv-bar flex-wrap: một hàng khi đủ chỗ, không thì xuống dòng
      child: LayoutBuilder(
        builder: (context, bc) => wide && bc.maxWidth >= 720
            ? Row(
                children: [
                  Expanded(child: crumbs),
                  const SizedBox(width: 8),
                  SizedBox(width: 240, child: search),
                  if (_canWrite)
                    for (final b in buttons) Padding(padding: const EdgeInsets.only(left: 8), child: b),
                ],
              )
            : Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [crumbs, SizedBox(width: wide ? 240 : bc.maxWidth, child: search), if (_canWrite) ...buttons]),
      ),
    );
    return RefreshIndicator(
      onRefresh: _loadDrive,
      child: ListView(
        padding: wide ? const EdgeInsets.fromLTRB(24, 16, 24, 40) : const EdgeInsets.fromLTRB(12, 14, 12, 30),
        children: [
          bar,
          if (r['emergency'] == true)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: mix(n.bad, .12, n.card2),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: n.bad.withValues(alpha: .35)),
              ),
              child: Row(
                children: [
                  NeoIcon('eye', size: 16, color: n.bad),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('Truy cập khẩn cấp: bạn chỉ xem và tải về được.', style: TextStyle(fontSize: 13, color: n.tx)),
                  ),
                ],
              ),
            ),
          if (d['searching'] == true)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('Kết quả tìm "$_q" trong toàn bộ kho', style: TextStyle(color: n.mut)),
            ),
          if (empty)
            CustomPaint(
              painter: _Dashed(n.line, 16),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 70, horizontal: 20),
                child: Column(
                  children: [
                    NeoIcon(_q.isNotEmpty ? 'search' : 'folder', size: 44, color: n.faint.withValues(alpha: .6)),
                    const SizedBox(height: 6),
                    Text(
                      _q.isNotEmpty
                          ? 'Không tìm thấy tệp nào.'
                          : _scope == 'chat'
                          ? 'Chưa có tệp nào được gửi trong các kênh bạn xem được.'
                          : _canWrite
                          ? 'Thư mục trống. Kéo thả tệp vào đây hoặc bấm Tải lên.'
                          : 'Thư mục trống.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: n.faint),
                    ),
                  ],
                ),
              ),
            )
          else
            // đủ cột chỉ khi bảng đủ rộng cho các cột cố định (~600px + tên); hẹp hơn thì gọn như điện thoại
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
                      Container(
                        height: 36,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: n.card2,
                          border: Border(bottom: BorderSide(color: n.line)),
                        ),
                        // cột .dv-c của tiêu đề lấy cỡ 13 màu --mut (luật .dv-c đứng sau .dv-head trong CSS)
                        child: _cols(
                          cols,
                          const Text('TÊN'),
                          Text(_scope == 'chat' ? 'GỬI Ở' : 'NGƯỜI TẢI LÊN', style: TextStyle(fontSize: 13, color: n.mut, letterSpacing: .65)),
                          Text('NGÀY', style: TextStyle(fontSize: 13, color: n.mut, letterSpacing: .65)),
                          Text(
                            'DUNG LƯỢNG',
                            textAlign: TextAlign.right,
                            style: TextStyle(fontSize: 13, color: n.mut, letterSpacing: .65),
                          ),
                          const SizedBox(),
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .55, color: n.faint),
                        ),
                      ),
                      for (final (i, f) in folders.indexed) _folderRow(f, cols, last: i == folders.length - 1 && files.isEmpty),
                      for (final (i, f) in files.indexed) _fileRow(f, cols, last: i == files.length - 1),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  /// .crumb
  Widget _crumb(String name, int? id, {required bool last}) {
    final n = context.neo;
    return _Hover(
      builder: (h) => GestureDetector(
        onTap: () => _openFolder(id),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(color: h ? n.card2 : null, borderRadius: BorderRadius.circular(8)),
          child: Text(
            name,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: last ? n.tx : n.mut),
          ),
        ),
      ),
    );
  }

  // Cột như .dv-head/.dv-row của web: Tên | Người tải lên 170 | Ngày 100 | Dung lượng 104 | nút 150 (điện thoại: tên | nút)
  Widget _cols(bool wide, Widget name, Widget who, Widget date, Widget size, Widget act, {TextStyle? style}) => DefaultTextStyle.merge(
    style: style,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    child: Row(
      children: [
        Expanded(child: name),
        if (wide) ...[
          const SizedBox(width: 10),
          SizedBox(width: 170, child: who),
          const SizedBox(width: 10),
          SizedBox(width: 100, child: date),
          const SizedBox(width: 10),
          SizedBox(width: 104, child: size),
          const SizedBox(width: 10),
          SizedBox(
            width: 150,
            child: Align(alignment: Alignment.centerRight, child: act),
          ),
        ] else ...[
          const SizedBox(width: 10),
          act,
        ],
      ],
    ),
  );

  Widget _row(
    bool wide, {
    required Widget lead,
    required String name,
    required VoidCallback onTap,
    required Widget who,
    required String date,
    required String size,
    required List<(String, String, VoidCallback, bool, String)> acts, // biểu tượng, nhãn, bấm, nút xoá, khoá "sure"
    required bool last,
  }) {
    final n = context.neo;
    final cell = TextStyle(fontSize: 13, color: n.mut);
    return _Hover(
      builder: (h) {
        final nameCell = GestureDetector(
          onTap: onTap,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: _Hover(
              builder: (hn) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    lead,
                    const SizedBox(width: 10),
                    Expanded(
                      child: Tooltip(
                        message: name,
                        waitDuration: const Duration(milliseconds: 600),
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: hn ? n.acct : n.tx, decoration: hn ? TextDecoration.underline : null, decorationColor: n.acct),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        // .dv-act: hiện khi rê chuột (điện thoại: luôn hiện)
        final act = Opacity(
          opacity: !wide || h || acts.any((a) => a.$5 == _sure) ? 1 : 0,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final a in acts)
                Padding(
                  padding: const EdgeInsets.only(left: 2),
                  child: Ib(
                    a.$1,
                    tip: a.$2,
                    size: 30,
                    iconSize: 15,
                    onTap: a.$3,
                    bg: a.$5 == _sure ? n.bad : null,
                    color: a.$5 == _sure ? Colors.white : n.mut,
                    hoverColor: a.$4 ? Colors.white : null,
                  ),
                ),
            ],
          ),
        );
        return Container(
          constraints: const BoxConstraints(minHeight: 50),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: h ? n.acc.withValues(alpha: .06) : null,
            border: last ? null : Border(bottom: BorderSide(color: n.line.withValues(alpha: .6))),
          ),
          child: _cols(
            wide,
            nameCell,
            who,
            Text(date),
            Text(
              size,
              textAlign: TextAlign.right,
              style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
            ),
            act,
            style: cell,
          ),
        );
      },
    );
  }

  Widget _folderRow(Map<String, dynamic> f, bool wide, {required bool last}) {
    final d = _data!;
    final can = d['write'] == true && (d['manage'] == true || f['userId'] == s.myId);
    final who = s.userById(f['userId'] as int).name;
    return _row(
      wide,
      lead: SizedBox(width: 34, height: 34, child: Center(child: SvgFolder(size: 26))),
      name: f['name'] as String,
      onTap: () => _openFolder(f['id'] as int),
      who: Text(who),
      date: _day(f['at'] as int),
      size: '—',
      last: last,
      acts: [
        if (can) ...[('edit', 'Đổi tên', () => _renameFolder(f), false, ''), ('trash', 'Xoá thư mục', () => _delete(f, folder: true), true, 'd${f['id']}')],
      ],
    );
  }

  Widget _fileRow(Map<String, dynamic> f, bool wide, {required bool last}) {
    final n = context.neo;
    final d = _data!;
    final can = d['write'] == true && (d['manage'] == true || f['userId'] == s.myId) && _scope != 'chat';
    final where = f['where'] as Map?;
    final uploader = s.userById(f['userId'] as int).name;
    final (k, c) = _kind(f);
    final badge = Container(
      constraints: const BoxConstraints(minWidth: 34),
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      alignment: Alignment.center,
      decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(8)),
      child: Text(
        k,
        maxLines: 1,
        style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800),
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
    return _row(
      wide,
      lead: lead,
      name: f['name'] as String,
      onTap: () => _preview(f),
      who: where != null
          ? Align(
              alignment: Alignment.centerLeft,
              child: GestureDetector(
                onTap: () {
                  s.go('chat');
                  s.open('c:${where['channelId']}');
                },
                child: Text(
                  '#${where['name']}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: n.acct, fontWeight: FontWeight.w700, decoration: TextDecoration.underline, decorationColor: n.acct),
                ),
              ),
            )
          : Text(uploader),
      date: _day(f['at'] as int),
      size: driveSize(f['size'] as num),
      last: last,
      acts: [
        ('download', 'Tải về', () => _download(context, s, f), false, ''),
        if (can) ...[
          ('edit', 'Đổi tên', () => _renameFile(f), false, ''),
          ('folder', 'Chuyển thư mục', () => _move(f), false, ''),
          ('trash', 'Xoá', () => _delete(f, folder: false), true, 'f${f['id']}'),
        ],
      ],
    );
  }

  /// .dv-ups: bảng tiến độ tải lên ở góc.
  Widget _upsPanel() {
    final n = context.neo;
    final done = _ups.where((p) => p.done || p.err != null).length;
    return Container(
      decoration: BoxDecoration(
        color: n.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: n.line),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .4), blurRadius: 50, offset: const Offset(0, 18))],
      ),
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(10),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 6),
            child: Text(
              done < _ups.length ? 'Đang tải lên $done/${_ups.length}' : 'Xong ${_ups.length} tệp',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: n.tx),
            ),
          ),
          for (final p in _ups)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: n.card,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.err != null ? n.bad : n.line),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: n.tx),
                            ),
                            Text(
                              p.err ?? (p.done ? 'Đã tải lên · ${driveSize(p.size)}' : '${(p.progress * 100).round()}% · ${driveSize(p.size)}'),
                              style: TextStyle(fontSize: 11, color: p.err != null ? n.bad : n.mut),
                            ),
                          ],
                        ),
                        if (!p.done && p.err == null)
                          Positioned(
                            left: 0,
                            bottom: -4,
                            child: LayoutBuilder(
                              builder: (_, _) => Container(
                                height: 3,
                                width: 200 * p.progress,
                                decoration: BoxDecoration(color: n.acc, borderRadius: BorderRadius.circular(2)),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (p.done)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: NeoIcon('check', size: 16, color: n.good),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Rê chuột: dựng lại con với trạng thái hover.
class _Hover extends StatefulWidget {
  const _Hover({required this.builder});
  final Widget Function(bool hover) builder;
  @override
  State<_Hover> createState() => _HoverState();
}

class _HoverState extends State<_Hover> {
  bool _h = false;
  @override
  Widget build(BuildContext context) => MouseRegion(onEnter: (_) => setState(() => _h = true), onExit: (_) => setState(() => _h = false), child: widget.builder(_h));
}

/// Biểu tượng thư mục của .dv-fold: nét #E8A93B, ruột tô 30%.
class SvgFolder extends StatelessWidget {
  const SvgFolder({super.key, this.size = 26});
  final double size;
  @override
  Widget build(BuildContext context) => SvgPicture.string(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="#E8A93B" fill-opacity=".3" stroke="#E8A93B" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">${neoIconPaths['folder']}</svg>',
    width: size,
    height: size,
  );
}

/// Viền nét đứt 2px (border: 2px dashed) của .dv-empty.
class _Dashed extends CustomPainter {
  _Dashed(this.color, this.radius);
  final Color color;
  final double radius;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)).deflate(1));
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 12) {
        canvas.drawPath(m.extractPath(d, math.min(d + 6, m.length)), p);
      }
    }
  }

  @override
  bool shouldRepaint(_Dashed old) => old.color != color;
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
    Widget row(int id, int lvl, Widget label, bool on) => _Hover(
      builder: (h) => GestureDetector(
        onTap: () => Navigator.pop(context, id),
        child: Container(
          padding: EdgeInsets.fromLTRB(12.0 + (lvl > 0 ? lvl * 20 : 0), 9, 12, 9),
          decoration: BoxDecoration(color: on ? n.acc.withValues(alpha: .16) : (h ? n.card2 : null), borderRadius: BorderRadius.circular(9)),
          child: Row(
            children: [
              const NeoIcon('folder', size: 16, color: Color(0xFFE8A93B)),
              const SizedBox(width: 8),
              Expanded(
                child: DefaultTextStyle.merge(
                  style: TextStyle(fontSize: 14, color: n.tx),
                  child: label,
                ),
              ),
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
    return ModalBody(
      title: 'Chuyển "${file['name']}"',
      icon: 'folder',
      children: [
        const SizedBox(height: 12),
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
    );
  }
}

/// Xem trước tệp toàn màn hình (.fpv): ảnh và văn bản xem ngay trong app, loại khác mở bằng ứng dụng của máy.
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
    const white60 = Color(0x99FFFFFF), white80 = Color(0xCCFFFFFF);
    final shadow = [BoxShadow(color: Colors.black.withValues(alpha: .5), blurRadius: 60, offset: const Offset(0, 20))];
    final Widget body;
    if (f['image'] == true) {
      body = InteractiveViewer(
        key: ValueKey(f['id']),
        maxScale: 6,
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), boxShadow: shadow),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.network(s.api.abs(f['url'] as String), headers: s.api.authHeaders),
            ),
          ),
        ),
      );
    } else if (mime.startsWith('text/plain')) {
      body = FutureBuilder<String>(
        future: _text[f['id'] as String] ??= _loadText(f),
        builder: (_, snap) => snap.hasData
            ? Center(
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 1000),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      snap.data!,
                      style: const TextStyle(color: Colors.black, fontFamily: 'monospace', fontSize: 13),
                    ),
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
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(8)),
              child: Text(
                k,
                style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Chưa xem trước được loại tệp này trong ứng dụng.',
              textAlign: TextAlign.center,
              style: TextStyle(color: white80),
            ),
            const SizedBox(height: 12),
            Btn.primary('Mở bằng ứng dụng', icon: 'link', onTap: () => _openWithOs(context, s, f)),
          ],
        ),
      );
    }
    final many = list.length > 1;
    Widget nav(String i, int d, String label) => _Hover(
      builder: (h) => Semantics(
        button: true,
        label: label,
        child: GestureDetector(
          onTap: () => _go(d),
          child: Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: h ? .25 : .12),
            ),
            child: NeoIcon(i, size: 24, color: Colors.white),
          ),
        ),
      ),
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.pop(context),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _go(1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _go(-1),
      },
      child: Focus(
        autofocus: true,
        child: Material(
          color: const Color(0xEB04060A),
          child: SafeArea(
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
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
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15),
                            ),
                            Text(
                              '${driveSize(f['size'] as num)} · ${s.userById(f['userId'] as int).name} · ${hhmm(t)}:${t.second.toString().padLeft(2, '0')} ${t.day}/${t.month}/${t.year}${many ? ' · ${_i + 1}/${list.length}' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: white60, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Btn('Tải về', icon: 'download', iconSize: 15, small: true, fg: context.neo.acct, onTap: () => _download(context, s, f)),
                      const SizedBox(width: 10),
                      Btn(null, icon: 'x', iconSize: 15, small: true, tip: 'Đóng', onTap: () => Navigator.pop(context)),
                    ],
                  ),
                ),
                Expanded(
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: GestureDetector(
                          onTap: () => Navigator.pop(context),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 70, vertical: 20),
                            child: GestureDetector(onTap: () {}, child: body),
                          ),
                        ),
                      ),
                      if (many) ...[
                        Positioned(left: 12, top: 0, bottom: 0, child: Center(child: nav('chevL', -1, 'Tệp trước'))),
                        Positioned(right: 12, top: 0, bottom: 0, child: Center(child: nav('chevR', 1, 'Tệp sau'))),
                      ],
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
