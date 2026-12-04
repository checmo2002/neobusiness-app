import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart';

// ---- dùng chung với Quản trị (admin.dart)

/// Màu phòng ban / màu nhận diện công ty (DEPT_COLORS của web).
const deptColors = ['#5B7CFA', '#2FB6A3', '#E0884F', '#B67AE8', '#D9607A', '#6AA84F', '#C9A227', '#4AA3D9', '#E25555', '#7C8594'];
const deptIcons = [
  'building',
  'crown',
  'chart',
  'coin',
  'users',
  'code',
  'megaphone',
  'palette',
  'scale',
  'briefcase',
  'truck',
  'headset',
  'wrench',
  'film',
  'camera',
  'book',
  'flask',
  'box',
  'heart',
  'star',
  'rocket',
  'folder',
];

/// Tên biểu tượng của web (phòng ban, nhóm) -> biểu tượng Material.
const webIcons = {
  'building': Icons.business,
  'crown': Icons.workspace_premium_outlined,
  'chart': Icons.bar_chart,
  'coin': Icons.paid_outlined,
  'users': Icons.groups_outlined,
  'code': Icons.code,
  'megaphone': Icons.campaign_outlined,
  'palette': Icons.palette_outlined,
  'scale': Icons.balance,
  'briefcase': Icons.work_outline,
  'truck': Icons.local_shipping_outlined,
  'headset': Icons.headset_mic_outlined,
  'wrench': Icons.build_outlined,
  'film': Icons.movie_outlined,
  'camera': Icons.photo_camera_outlined,
  'book': Icons.menu_book_outlined,
  'flask': Icons.science_outlined,
  'box': Icons.inventory_2_outlined,
  'heart': Icons.favorite_border,
  'star': Icons.star_outline,
  'rocket': Icons.rocket_launch_outlined,
  'folder': Icons.folder_outlined,
  'bolt': Icons.bolt,
  'lock': Icons.lock_outline,
  'flag': Icons.flag_outlined,
};
IconData webIcon(String? k) => webIcons[k] ?? Icons.folder_outlined;

Color hexColor(Object? s, [Color fallback = const Color(0xFF7C5CFF)]) => s is String && RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(s) ? Color(int.parse('FF${s.substring(1)}', radix: 16)) : fallback;

/// Đoán biểu tượng từ tên phòng ban (guessIcon của web).
String guessDeptIcon(Map d) {
  if (d['kind'] == 'leadership') return 'crown';
  final n = foldVi('${d['name'] ?? ''}').replaceAll(RegExp(r'[^a-z0-9]+'), '');
  const map = [
    ('kinhdoanh|sale|banhang', 'chart'),
    ('ketoan|taichinh|finance', 'coin'),
    ('nhansu|tuyendung|hr', 'users'),
    ('kythuat|congnghe|laptrinh|phanmem|dev', 'code'),
    ('marketing|truyenthong|quangcao', 'megaphone'),
    ('thietke|design|sangtao|mythuat', 'palette'),
    ('phapche|phaply|legal', 'scale'),
    ('hanhchinh|vanphong', 'briefcase'),
    ('kho|vanchuyen|logistic|giaohang', 'truck'),
    ('cskh|hotro|chamsoc|support', 'headset'),
    ('sanxuat|baotri|vanhanh', 'wrench'),
    ('phim|video|studio|hauky', 'film'),
    ('photo|chupanh|hinhanh', 'camera'),
    ('daotao|hoc', 'book'),
    ('nghiencuu|research', 'flask'),
  ];
  for (final (re, ic) in map) {
    if (RegExp(re).hasMatch(n)) return ic;
  }
  return 'folder';
}

String deptColorOf(Map d) => d['color'] as String? ?? deptColors[((d['id'] ?? 0) as int) % deptColors.length];

/// Ảnh / biểu tượng phòng ban (deptAvatar của web).
class DeptAvatar extends StatelessWidget {
  const DeptAvatar(this.store, this.d, {super.key, this.size = 40});
  final Store store;
  final Map d;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(color: hexColor(deptColorOf(d)), borderRadius: BorderRadius.circular(size * .28)),
    child: d['image'] != null
        ? Image.network(store.api.abs(d['image'] as String), headers: store.api.authHeaders, fit: BoxFit.cover)
        : Icon(webIcon(d['icon'] as String? ?? guessDeptIcon(d)), color: Colors.white, size: size * .5),
  );
}

/// Khung một mục (section.panel của web).
class AdminPanel extends StatelessWidget {
  const AdminPanel(this.title, {super.key, required this.children, this.icon, this.note});
  final String title;
  final IconData? icon;
  final String? note;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    // Material (không phải Container có màu) để ô đánh dấu dạng ListTile bên trong vẫn hiện hiệu ứng bấm
    return Material(
      color: n.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: n.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Row(
                children: [
                  if (icon != null) ...[Icon(icon, size: 18), const SizedBox(width: 8)],
                  Expanded(
                    child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
            ),
            if (note != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(note!, style: TextStyle(color: n.mut, fontSize: 13.5)),
              ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// Tiêu đề trang (header.top của web).
class PageHead extends StatelessWidget {
  const PageHead(this.icon, this.title, this.sub, {super.key});
  final IconData icon;
  final String title, sub;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(color: n.acc.withValues(alpha: .14), borderRadius: BorderRadius.circular(11)),
          child: Icon(icon, color: n.acc, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              Text(sub, style: TextStyle(color: n.mut, fontSize: 13)),
            ],
          ),
        ),
      ],
    );
  }
}

void adminToast(BuildContext context, String msg, [int ms = 4000]) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
  SnackBar(
    content: Text(msg),
    duration: Duration(milliseconds: ms),
  ),
);

/// Ô chọn màu tròn.
class Swatch extends StatelessWidget {
  const Swatch(this.color, {super.key, required this.on, required this.onTap, this.label});
  final Color? color; // null: "mặc định"
  final bool on;
  final VoidCallback onTap;
  final String? label;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Semantics(
      button: true,
      selected: on,
      label: label,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: color ?? n.card2,
            shape: BoxShape.circle,
            border: Border.all(color: on ? n.tx : n.line, width: on ? 2.5 : 1),
          ),
          child: color == null ? Icon(Icons.block, size: 16, color: n.faint) : (on ? const Icon(Icons.check, size: 16, color: Colors.white) : null),
        ),
      ),
    );
  }
}

// ---- ảnh: chọn, cắt giữa theo đúng cỡ của web (PICK), tải lên /api/upload

const pickSizes = {'co-avatar': (256, 256), 'co-banner': (960, 320), 'co-slide': (1440, 480), 'dept-image': (256, 256), 'me-avatar': (256, 256), 'me-banner': (960, 384)};

Future<List<int>> _cropCenter(List<int> bytes, int w, int h) async {
  final codec = await ui.instantiateImageCodec(Uint8List.fromList(bytes));
  final img = (await codec.getNextFrame()).image;
  final r = math.max(w / img.width, h / img.height);
  final sw = w / r, sh = h / r;
  final rec = ui.PictureRecorder();
  Canvas(rec).drawImageRect(img, Rect.fromLTWH((img.width - sw) / 2, (img.height - sh) / 2, sw, sh), Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..filterQuality = FilterQuality.high);
  final out = await rec.endRecording().toImage(w, h);
  return (await out.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
}

/// Chọn ảnh, cắt / thu nhỏ như web rồi tải lên. Trả về đường dẫn `/u/...`, hoặc null khi bỏ chọn.
Future<String?> pickAndUploadImage(Store s, String kind) async {
  final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['png', 'jpg', 'jpeg', 'webp', 'gif']);
  if (picked.isEmpty) return null;
  final f = picked.first;
  var bytes = await f.readAsBytes();
  if (bytes.length > 15 * 1048576) throw ApiError(400, 'Ảnh quá lớn (tối đa 15 MB)');
  final (w, h) = pickSizes[kind]!;
  final gif = f.name.toLowerCase().endsWith('.gif') && bytes.length <= 2 * 1048576; // giữ ảnh động
  if (!gif) {
    try {
      bytes = Uint8List.fromList(await _cropCenter(bytes, w, h));
    } catch (_) {
      throw ApiError(400, 'Chọn ảnh PNG, JPG, WEBP hoặc GIF');
    }
  }
  final r = await s.api.upload('/api/upload', bytes) as Map;
  return r['url'] as String;
}

const verifyStatus = {'none': 'Chưa xác minh', 'pending': 'Đang chờ duyệt', 'verified': 'Đã xác minh', 'rejected': 'Bị từ chối'};
const _badgeColors = {'gold': Color(0xFFF5C400), 'blue': Color(0xFF1D9BF0), 'red': Color(0xFFE8192F), 'grey': Color(0xFF9CA6B4)};

/// Tích xác minh của công ty (badgeIcon của web).
Widget companyBadge(Map c, [double size = 18]) {
  final col = _badgeColors[c['badge']];
  if (col == null) return const SizedBox.shrink();
  return Tooltip(
    message: 'Đã xác minh · ${c['badgeName'] ?? ''}',
    child: Icon(Icons.verified, color: col, size: size, semanticLabel: 'Đã xác minh: ${c['badgeName'] ?? ''}'),
  );
}

// ---------------------------------------------------------------- Cài đặt công ty

/// Mục "Cài đặt công ty" (view company của web): hồ sơ công ty, banner Trang chủ, giao diện phòng ban.
/// Quản trị viên thấy cả trang; trưởng / phó phòng chỉ thấy phần phòng ban của mình.
class CompanySettingsPage extends StatefulWidget {
  const CompanySettingsPage(this.store, {super.key});
  final Store store;
  @override
  State<CompanySettingsPage> createState() => _CompanySettingsPageState();
}

class _CompanySettingsPageState extends State<CompanySettingsPage> {
  Store get s => widget.store;
  final _name = TextEditingController(), _desc = TextEditingController(), _dname = TextEditingController();
  String? _accent;
  String _coSig = '';
  final Map<int, TextEditingController> _links = {};
  int? _editDept;
  Map<String, dynamic>? _draft; // {id, icon, color}
  bool? _contracts;
  bool _busy = false;

  bool get _admin => s.me['isAdmin'] == true;
  Map<String, dynamic> get _co => s.company;
  List<Map<String, dynamic>> get _slides => ((_co['slides'] ?? []) as List).map((x) => (x as Map).cast<String, dynamic>()).toList();
  List<Map<String, dynamic>> get _depts => s.departments.where((d) => d['canManage'] == true).toList();

  @override
  void initState() {
    super.initState();
    s.addListener(_onStore);
    _sync();
  }

  @override
  void dispose() {
    s.removeListener(_onStore);
    for (final c in [_name, _desc, _dname, ..._links.values]) {
      c.dispose();
    }
    super.dispose();
  }

  void _onStore() {
    if (mounted) setState(_sync);
  }

  // Có sự kiện "refresh": điền lại theo máy chủ, trừ khi đang gõ (giống web không vẽ lại khi ô đang được chọn).
  void _sync() {
    final sig = jsonEncode(_co);
    final typing = FocusManager.instance.primaryFocus?.context?.findAncestorStateOfType<_CompanySettingsPageState>() == this;
    if (sig != _coSig && !typing) {
      _coSig = sig;
      _name.text = _co['name'] as String? ?? '';
      _desc.text = _co['description'] as String? ?? '';
      _accent = _co['accent'] as String?;
      final sl = _slides;
      for (var i = 0; i < sl.length; i++) {
        (_links[i] ??= TextEditingController()).text = sl[i]['link'] as String? ?? '';
      }
    }
    final ds = _depts;
    if (!ds.any((d) => d['id'] == _editDept)) _pickDept(ds.firstOrNull?['id'] as int?);
  }

  void _pickDept(int? id) {
    _editDept = id;
    final d = s.departments.where((x) => x['id'] == id).firstOrNull;
    _draft = d == null ? null : {'id': d['id'], 'icon': d['icon'] ?? guessDeptIcon(d), 'color': deptColorOf(d)};
    _dname.text = d?['name'] as String? ?? '';
    _contracts = d?['contracts'] == true;
  }

  Future<void> _run(Future<void> Function() f, [String? ok]) async {
    setState(() => _busy = true);
    try {
      await f();
      await s.loadBootstrap();
      if (mounted && ok != null) adminToast(context, ok);
    } on ApiError catch (e) {
      if (mounted) adminToast(context, e.message, 6000);
    } catch (_) {
      if (mounted) adminToast(context, 'Có lỗi, thử lại sau');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _co2(Map<String, dynamic> body, [String? ok]) => _run(() => s.api.post('/api/company/profile', body), ok);

  Future<void> _pick(String kind, [int? deptId]) => _run(() async {
    final url = await pickAndUploadImage(s, kind);
    if (url == null) return;
    await s.api.post(
      switch (kind) {
        'dept-image' => '/api/departments/$deptId/profile',
        _ => '/api/company/profile',
      },
      switch (kind) {
        'co-avatar' => {'avatar': url},
        'co-banner' => {'banner': url},
        'co-slide' => {
          'slides': [
            ..._slides,
            {'img': url, 'link': ''},
          ],
        },
        _ => {'image': url},
      },
    );
    if (mounted) adminToast(context, 'Đã cập nhật ảnh');
  });

  Future<void> _saveCompany() {
    final verified = _co['verifyStatus'] == 'verified';
    FocusManager.instance.primaryFocus?.unfocus();
    return _co2({if (!verified) 'name': _name.text, 'description': _desc.text, 'accent': _accent ?? ''}, 'Đã lưu thông tin công ty');
  }

  Future<void> _slidesSave(List<Map<String, dynamic>> sl, [String? ok]) => _co2({'slides': sl}, ok);

  void _saveLink(int i) {
    final sl = _slides;
    if (i >= sl.length) return;
    final v = _links[i]!.text.trim();
    if (v == (sl[i]['link'] ?? '')) return;
    sl[i] = {...sl[i], 'link': v};
    _slidesSave(sl, 'Đã lưu liên kết banner');
  }

  Future<void> _saveDept() {
    final dr = _draft!;
    final d = s.departments.firstWhere((x) => x['id'] == dr['id']);
    return _run(
      () => s.api.post('/api/departments/${dr['id']}/profile', {
        'icon': dr['icon'],
        'color': dr['color'],
        if (_admin) 'name': _dname.text,
        if (_admin && d['kind'] != 'leadership') 'contracts': _contracts,
      }),
      'Đã lưu phòng ban',
    ).then((_) {
      if (mounted) setState(() => _pickDept(dr['id'] as int)); // đọc lại bản nháp từ máy chủ
    });
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final depts = _depts;
    if (!_admin && depts.isEmpty) {
      return Center(
        child: Text('Chỉ quản trị viên hoặc trưởng / phó phòng mở được trang này.', style: TextStyle(color: n.mut)),
      );
    }
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 1000;
        final pad = c.maxWidth >= 760 ? 24.0 : 14.0;
        final left = <Widget>[if (_admin) _profile(n)];
        final right = <Widget>[if (_admin) _slidesPanel(n), if (depts.isNotEmpty) _deptPanel(n, depts)];
        Widget col(List<Widget> xs) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final x in xs) Padding(padding: const EdgeInsets.only(bottom: 16), child: x)],
        );
        return AbsorbPointer(
          absorbing: _busy,
          child: ListView(
            padding: EdgeInsets.fromLTRB(pad, 16, pad, 24),
            children: [
              PageHead(Icons.settings_outlined, 'Cài đặt công ty', _admin ? 'Ảnh đại diện, banner, thông tin công ty và giao diện phòng ban' : 'Giao diện phòng ban bạn phụ trách'),
              if (_busy) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator(minHeight: 2)) else const SizedBox(height: 10),
              const SizedBox(height: 8),
              if (wide && left.isNotEmpty)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: col(left)),
                    const SizedBox(width: 16),
                    Expanded(child: col(right)),
                  ],
                )
              else
                col([...left, ...right]),
            ],
          ),
        );
      },
    );
  }

  Widget _profile(Neo n) {
    final c = _co;
    final verified = c['verifyStatus'] == 'verified';
    final accent = hexColor(c['accent'], const Color(0xFFD0313A));
    final desc = '${c['description'] ?? ''}';
    return AdminPanel(
      'Hồ sơ công ty',
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: AspectRatio(
            aspectRatio: 3,
            child: Stack(
              fit: StackFit.expand,
              children: [
                c['banner'] != null
                    ? Image.network(s.api.abs(c['banner'] as String), headers: s.api.authHeaders, fit: BoxFit.cover)
                    : DecoratedBox(
                        decoration: BoxDecoration(gradient: LinearGradient(colors: [accent, Color.lerp(accent, const Color(0xFF0E1014), .65)!])),
                      ),
                Positioned(
                  right: 8,
                  bottom: 8,
                  child: Wrap(
                    spacing: 6,
                    children: [
                      FilledButton.tonalIcon(onPressed: () => _pick('co-banner'), icon: const Icon(Icons.image_outlined, size: 16), label: Text(c['banner'] != null ? 'Đổi banner' : 'Thêm banner')),
                      if (c['banner'] != null) IconButton.filledTonal(tooltip: 'Xoá banner', onPressed: () => _co2({'banner': null}), icon: const Icon(Icons.delete_outline, size: 18)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Semantics(
              button: true,
              label: 'Đổi ảnh đại diện công ty',
              child: InkWell(borderRadius: BorderRadius.circular(20), onTap: () => _pick('co-avatar'), child: _coFace(n, c, 72)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          '${c['name'] ?? ''}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                        ),
                      ),
                      const SizedBox(width: 6),
                      companyBadge(c, 20),
                    ],
                  ),
                  Text('${c['planName'] ?? ''}${desc.isNotEmpty ? ' · $desc' : ''}', style: TextStyle(color: n.mut, fontSize: 13)),
                  Text('Xác minh: ${verifyStatus[c['verifyStatus']] ?? c['verifyStatus']}${verified ? ' · ${c['badgeName'] ?? ''}' : ''}', style: TextStyle(color: n.faint, fontSize: 12.5)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(onPressed: () => _pick('co-avatar'), icon: const Icon(Icons.image_outlined, size: 18), label: const Text('Đổi ảnh đại diện')),
            if (c['avatar'] != null)
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: n.bad),
                onPressed: () => _co2({'avatar': null}),
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('Xoá ảnh đại diện'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text('Ảnh đại diện cắt vuông 256×256, banner 960×320 (tỉ lệ 3:1). Banner hiện ở đầu cột kênh của mọi người.', style: TextStyle(color: n.faint, fontSize: 13)),
        const SizedBox(height: 14),
        TextField(
          controller: _name,
          enabled: !verified,
          maxLength: 80,
          decoration: InputDecoration(labelText: 'Tên công ty${verified ? ' (đã khoá vì công ty đã xác minh)' : ''}', counterText: ''),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _desc,
          minLines: 2,
          maxLines: 4,
          maxLength: 300,
          decoration: const InputDecoration(labelText: 'Mô tả ngắn', hintText: 'Ví dụ: Studio sản xuất nội dung số', counterText: ''),
        ),
        const SizedBox(height: 12),
        Text('Màu nhận diện (dùng khi chưa có ảnh đại diện hoặc banner)', style: TextStyle(color: n.mut, fontSize: 13)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final col in deptColors) Swatch(hexColor(col), on: _accent == col, label: 'Màu $col', onTap: () => setState(() => _accent = col)),
            Swatch(null, on: _accent == null, label: 'Màu mặc định', onTap: () => setState(() => _accent = null)),
          ],
        ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(onPressed: _saveCompany, child: const Text('Lưu thông tin công ty')),
        ),
      ],
    );
  }

  Widget _coFace(Neo n, Map c, double size) {
    final words = '${c['name'] ?? '?'}'.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final ini = words.isEmpty ? '?' : (words.first[0] + (words.length > 1 ? words.last[0] : '')).toUpperCase();
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: c['accent'] != null ? hexColor(c['accent']) : n.card2, borderRadius: BorderRadius.circular(size * .26)),
      child: c['avatar'] != null
          ? Image.network(s.api.abs(c['avatar'] as String), headers: s.api.authHeaders, fit: BoxFit.cover, width: size, height: size)
          : Text(
              ini,
              style: TextStyle(fontSize: size / 3.1, fontWeight: FontWeight.w800, color: c['accent'] != null ? Colors.white : n.tx),
            ),
    );
  }

  Widget _slidesPanel(Neo n) {
    final sl = _slides;
    return AdminPanel(
      'Banner Trang chủ',
      note: 'Hiện ở đầu Trang chủ của mọi người, tự chuyển mỗi 6 giây. Ảnh cắt 1440×480 (3:1); GIF động dưới 2 MB được giữ nguyên. Tối đa 6 banner, mỗi banner có thể gắn một liên kết.',
      children: [
        for (var i = 0; i < sl.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: LayoutBuilder(
              builder: (context, c) {
                final img = ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    width: c.maxWidth >= 480 ? 120 : c.maxWidth,
                    child: AspectRatio(
                      aspectRatio: 3,
                      child: Image.network(s.api.abs(sl[i]['img'] as String), headers: s.api.authHeaders, fit: BoxFit.cover, semanticLabel: 'Banner ${i + 1}'),
                    ),
                  ),
                );
                final link = Focus(
                  onFocusChange: (f) => f ? null : _saveLink(i),
                  child: Semantics(
                    label: 'Liên kết của banner ${i + 1}',
                    child: TextField(
                      controller: _links[i] ??= TextEditingController(text: sl[i]['link'] as String? ?? ''),
                      decoration: const InputDecoration(hintText: 'Liên kết khi bấm vào (không bắt buộc)', isDense: true),
                      onSubmitted: (_) => _saveLink(i),
                    ),
                  ),
                );
                final btns = [
                  IconButton(
                    tooltip: 'Đưa banner ${i + 1} lên trước',
                    onPressed: i == 0
                        ? null
                        : () => _slidesSave(
                            [...sl]
                              ..insert(i - 1, sl[i])
                              ..removeAt(i + 1),
                          ),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  IconButton(
                    tooltip: 'Xoá banner ${i + 1}',
                    onPressed: () => _slidesSave([...sl]..removeAt(i)),
                    icon: Icon(Icons.delete_outline, color: n.bad),
                  ),
                ];
                if (c.maxWidth >= 480) {
                  return Row(
                    children: [
                      img,
                      const SizedBox(width: 10),
                      Expanded(child: link),
                      ...btns,
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    img,
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(child: link),
                        ...btns,
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        if (sl.length < 6)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(onPressed: () => _pick('co-slide'), icon: const Icon(Icons.image_outlined, size: 18), label: const Text('Thêm banner')),
          ),
      ],
    );
  }

  Widget _deptPanel(Neo n, List<Map<String, dynamic>> depts) {
    final d = s.departments.where((x) => x['id'] == _editDept).firstOrNull;
    final dr = _draft;
    return AdminPanel(
      'Phòng ban',
      note: 'Mỗi phòng ban có biểu tượng hoặc ảnh riêng, hiện trên thanh bên trái khi bấm vào ảnh công ty.${_admin ? ' Trưởng và phó phòng cũng tự sửa được phòng của mình.' : ''}',
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final x in depts)
              ChoiceChip(selected: x['id'] == _editDept, avatar: DeptAvatar(s, x, size: 24), label: Text('${x['name']}'), onSelected: (_) => setState(() => _pickDept(x['id'] as int))),
          ],
        ),
        if (d != null && dr != null) ...[
          const SizedBox(height: 16),
          Wrap(
            spacing: 16,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DeptAvatar(s, {...d, 'icon': dr['icon'], 'color': dr['color']}, size: 92),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _pick('dept-image', d['id'] as int),
                    icon: const Icon(Icons.image_outlined, size: 18),
                    label: Text(d['image'] != null ? 'Đổi ảnh phòng ban' : 'Dùng ảnh riêng'),
                  ),
                  if (d['image'] != null) ...[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: n.bad),
                      onPressed: () => _run(() => s.api.post('/api/departments/${d['id']}/profile', {'image': null})),
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('Bỏ ảnh, dùng biểu tượng'),
                    ),
                  ],
                ],
              ),
            ],
          ),
          if (d['image'] != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text('Phòng ban đang dùng ảnh riêng. Biểu tượng và màu bên dưới hiện khi bỏ ảnh.', style: TextStyle(color: n.faint, fontSize: 13)),
            ),
          if (_admin) ...[
            const SizedBox(height: 14),
            TextField(
              controller: _dname,
              maxLength: 60,
              decoration: const InputDecoration(labelText: 'Tên phòng ban', counterText: ''),
            ),
          ],
          const SizedBox(height: 14),
          Text('Biểu tượng', style: TextStyle(color: n.mut, fontSize: 13)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final k in deptIcons)
                Semantics(
                  selected: k == dr['icon'],
                  child: IconButton(
                    tooltip: k,
                    isSelected: k == dr['icon'],
                    style: IconButton.styleFrom(
                      backgroundColor: k == dr['icon'] ? n.acc.withValues(alpha: .16) : n.card2,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () => setState(() => dr['icon'] = k),
                    icon: Icon(webIcon(k), size: 20, color: k == dr['icon'] ? n.acct : n.mut),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text('Màu nền', style: TextStyle(color: n.mut, fontSize: 13)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (final col in deptColors) Swatch(hexColor(col), on: col == dr['color'], label: 'Màu $col', onTap: () => setState(() => dr['color'] = col))],
          ),
          if (_admin && d['kind'] != 'leadership') ...[
            const SizedBox(height: 12),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _contracts ?? false,
              onChanged: (v) => setState(() => _contracts = v),
              title: const Text('Phòng này dùng Hợp đồng', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('Nhân viên phòng thấy mục Hợp đồng, tạo và theo dõi hợp đồng bán hàng. Ban lãnh đạo và quản trị viên luôn thấy.', style: TextStyle(color: n.mut, fontSize: 12.5)),
            ),
          ],
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(onPressed: _saveDept, child: const Text('Lưu phòng ban')),
          ),
        ],
      ],
    );
  }
}
