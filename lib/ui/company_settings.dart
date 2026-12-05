import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'admin.dart' show pageCols;
import 'common.dart';
import 'daily_kit.dart' show Btn, BtnKind, isPhone, mix, pagePad, webEmpty;
import 'icons.dart';
import 'jobs.dart' show HrHeader, hrCheck, hrToast, hrField, hrInput, hrInputText;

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

/// Khung một mục section.panel của web: nền --card, viền, bo 14, đệm 20; h2 17px (biểu tượng 18 cách 8),
/// đoạn ghi chú p.muted cách tiêu đề 4 và cách nội dung [noteGap] (12).
class AdminPanel extends StatelessWidget {
  const AdminPanel(this.title, {super.key, required this.children, this.icon, this.note, this.noteWidget, this.noteGap = 12});
  final String title;
  final Object? icon; // tên biểu tượng web hoặc IconData
  final String? note;
  final Widget? noteWidget;
  final double noteGap;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final hasNote = note != null || noteWidget != null;
    // Material (không phải Container có màu) để ô đánh dấu dạng ListTile bên trong vẫn hiện hiệu ứng bấm
    return Material(
      color: n.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: n.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Row(
                children: [
                  if (icon != null) ...[
                    switch (icon) {
                      final String k => NeoIcon(k, size: 18, color: n.tx),
                      final IconData d => Icon(d, size: 18, color: n.tx),
                      _ => const SizedBox.shrink(),
                    },
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: n.tx, height: 1.3)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            if (hasNote) ...[noteWidget ?? Text(note!, style: TextStyle(color: n.mut, fontSize: 15)), SizedBox(height: noteGap)] else const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }
}

void adminToast(BuildContext context, String msg, [int ms = 4000]) => hrToast(context, msg, ms);

/// Ô chọn màu tròn .sw của web (30px, viền trong mờ; đang chọn có vòng --tx); [color] null: ô "mặc định" sọc chéo.
class Swatch extends StatelessWidget {
  const Swatch(this.color, {super.key, required this.on, required this.onTap, this.label});
  final Color? color;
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
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: on ? [BoxShadow(color: n.card, spreadRadius: 2), BoxShadow(color: n.tx, spreadRadius: 4)] : null,
            ),
            child: ClipOval(
              child: CustomPaint(
                painter: _SwPaint(color, n.card2, n.line),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SwPaint extends CustomPainter {
  _SwPaint(this.color, this.a, this.b);
  final Color? color;
  final Color a, b;
  @override
  void paint(Canvas c, Size s) {
    final r = Offset.zero & s;
    if (color != null) {
      c.drawRect(r, Paint()..color = color!);
    } else {
      // repeating-linear-gradient(45deg, card2 0 4px, line 4px 8px)
      c.drawRect(r, Paint()..color = a);
      final p = Paint()
        ..color = b
        ..strokeWidth = 4 / math.sqrt2 * 1.4;
      for (var x = -s.height; x < s.width + s.height; x += 8 * math.sqrt2) {
        c.drawLine(Offset(x, s.height), Offset(x + s.height, 0), p);
      }
    }
    c.drawCircle(s.center(Offset.zero), s.width / 2 - .5, Paint()
      ..style = PaintingStyle.stroke
      ..color = const Color(0x26000000));
  }

  @override
  bool shouldRepaint(_SwPaint o) => o.color != color || o.a != a || o.b != b;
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
/// Tích xác minh của công ty (badgeIcon của web).
Widget companyBadge(Map c, [double size = 18]) => VerifiedBadge(c, size: size);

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
    final head = HrHeader(null, 'Cài đặt công ty', _admin ? 'Ảnh đại diện, banner, thông tin công ty và giao diện phòng ban' : 'Giao diện phòng ban bạn phụ trách', pad: 24, store: s);
    if (!_admin && depts.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          head,
          Expanded(child: webEmpty(context, 'Chỉ quản trị viên hoặc trưởng / phó phòng mở được trang này.')),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        head,
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: AbsorbPointer(
            absorbing: _busy,
            child: ListView(
              padding: pagePad(context),
              children: [
                _admin ? pageCols(tall: _profile(n), side: [_slidesPanel(n), if (depts.isNotEmpty) _deptPanel(n, depts)]) : _deptPanel(n, depts),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// label.field: nhãn 13/700 cách trên 14.
  Widget _field(String label, Widget child) => Padding(padding: const EdgeInsets.only(top: 14), child: hrField(context, label, child));

  Widget _profile(Neo n) {
    final c = _co;
    final verified = c['verifyStatus'] == 'verified';
    final accent = hexColor(c['accent'], const Color(0xFFD0313A));
    final desc = '${c['description'] ?? ''}';
    Widget darkBtn(String? label, String icon, VoidCallback onTap) => MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(color: Colors.black.withValues(alpha: .55), borderRadius: BorderRadius.circular(10)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              NeoIcon(icon, size: 16, color: Colors.white),
              if (label != null) ...[const SizedBox(width: 8), Text(label, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600))],
            ],
          ),
        ),
      ),
    );
    return AdminPanel(
      'Hồ sơ công ty',
      children: [
        const SizedBox(height: 6), // .co-card cách tiêu đề 14
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(14)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LayoutBuilder(
                builder: (context, b) => SizedBox(
                  height: (b.maxWidth / 3).clamp(0, 220),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      c['banner'] != null
                          ? Image.network(s.api.abs(c['banner'] as String), headers: s.api.authHeaders, fit: BoxFit.cover)
                          : DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: const Alignment(-.87, -.5),
                                  end: const Alignment(.87, .5),
                                  colors: [accent, Color.lerp(const Color(0xFF0E1014), accent, .35)!],
                                ),
                              ),
                            ),
                      Positioned(
                        right: 10,
                        bottom: 10,
                        child: Row(
                          children: [
                            darkBtn(c['banner'] != null ? 'Đổi banner' : 'Thêm banner', 'image', () => _pick('co-banner')),
                            if (c['banner'] != null) ...[const SizedBox(width: 6), darkBtn(null, 'trash', () => _co2({'banner': null}))],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // .co-big: margin-top -36 (ảnh trồi lên banner, hàng chỉ cao 84 − 36)
                    SizedBox(
                      width: 84,
                      height: 48,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned(
                            top: -36,
                            left: 0,
                            child: Semantics(
                        button: true,
                        label: 'Đổi ảnh đại diện công ty',
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            onTap: () => _pick('co-avatar'),
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Container(
                                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), boxShadow: [BoxShadow(color: n.card2, spreadRadius: 5)]),
                                  child: Cav(s, c, size: 84, radius: 20),
                                ),
                                Positioned(
                                  right: -4,
                                  bottom: -4,
                                  child: Container(
                                    width: 28,
                                    height: 28,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(color: n.acc, shape: BoxShape.circle),
                                    child: const NeoIcon('image', size: 15, color: Colors.white),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text('${c['name'] ?? ''}', overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: n.tx)),
                                ),
                                const SizedBox(width: 8),
                                companyBadge(c, 20),
                              ],
                            ),
                            Text('${c['planName'] ?? ''}${desc.isNotEmpty ? ' · $desc' : ''}', style: TextStyle(color: n.mut, fontSize: 13)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            Btn('Đổi ảnh đại diện', icon: 'image', iconSize: 18, onTap: () => _pick('co-avatar')),
            if (c['avatar'] != null) Btn('Xoá ảnh đại diện', icon: 'trash', iconSize: 18, kind: BtnKind.danger, onTap: () => _co2({'avatar': null})),
          ],
        ),
        const SizedBox(height: 10),
        Text('Ảnh đại diện cắt vuông 256×256, banner 960×320 (tỉ lệ 3:1). Banner hiện ở đầu cột kênh của mọi người.', style: TextStyle(color: n.faint, fontSize: 13)),
        _field(
          'Tên công ty${verified ? ' (đã khoá vì công ty đã xác minh)' : ''}',
          TextField(controller: _name, enabled: !verified, maxLength: 80, style: hrInputText.copyWith(color: n.tx), decoration: hrInput(context)),
        ),
        _field(
          'Mô tả ngắn',
          TextField(controller: _desc, minLines: 2, maxLines: 4, maxLength: 300, style: hrInputText.copyWith(color: n.tx), decoration: hrInput(context, hint: 'Ví dụ: Studio sản xuất nội dung số')),
        ),
        _field(
          'Màu nhận diện (dùng khi chưa có ảnh đại diện hoặc banner)',
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final col in deptColors) Swatch(hexColor(col), on: _accent == col, label: 'Màu $col', onTap: () => setState(() => _accent = col)),
              Swatch(null, on: _accent == null, label: 'Màu mặc định', onTap: () => setState(() => _accent = null)),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Align(alignment: Alignment.centerLeft, child: Btn('Lưu thông tin công ty', kind: BtnKind.primary, onTap: _saveCompany)),
      ],
    );
  }

  Widget _slidesPanel(Neo n) {
    final sl = _slides;
    return AdminPanel(
      'Banner Trang chủ',
      note: 'Hiện ở đầu Trang chủ của mọi người, tự chuyển mỗi 6 giây. Ảnh cắt 1440×480 (3:1); GIF động dưới 2 MB được giữ nguyên. Tối đa 6 banner, mỗi banner có thể gắn một liên kết.',
      noteGap: 0,
      children: [
        for (var i = 0; i < sl.length; i++)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 12 : 8),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    width: isPhone(context) ? 84 : 120,
                    child: AspectRatio(
                      aspectRatio: 3,
                      child: Image.network(s.api.abs(sl[i]['img'] as String), headers: s.api.authHeaders, fit: BoxFit.cover, semanticLabel: 'Banner ${i + 1}'),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Focus(
                    onFocusChange: (f) => f ? null : _saveLink(i),
                    child: Semantics(
                      label: 'Liên kết của banner ${i + 1}',
                      child: TextField(
                        controller: _links[i] ??= TextEditingController(text: sl[i]['link'] as String? ?? ''),
                        style: hrInputText.copyWith(color: n.tx),
                        decoration: hrInput(context, hint: 'Liên kết khi bấm vào (không bắt buộc)'),
                        onSubmitted: (_) => _saveLink(i),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Btn(
                  null,
                  icon: 'chevL',
                  small: true,
                  tip: 'Đưa banner ${i + 1} lên trước',
                  onTap: i == 0
                      ? null
                      : () => _slidesSave(
                          [...sl]
                            ..insert(i - 1, sl[i])
                            ..removeAt(i + 1),
                        ),
                ),
                const SizedBox(width: 8),
                Btn(null, icon: 'trash', small: true, kind: BtnKind.danger, tip: 'Xoá banner ${i + 1}', onTap: () => _slidesSave([...sl]..removeAt(i))),
              ],
            ),
          ),
        if (sl.length < 6) ...[
          const SizedBox(height: 12),
          Align(alignment: Alignment.centerLeft, child: Btn('Thêm banner', icon: 'image', iconSize: 18, onTap: () => _pick('co-slide'))),
        ],
      ],
    );
  }

  Widget _deptPanel(Neo n, List<Map<String, dynamic>> depts) {
    final d = s.departments.where((x) => x['id'] == _editDept).firstOrNull;
    final dr = _draft;
    return AdminPanel(
      'Phòng ban',
      note: 'Mỗi phòng ban có biểu tượng hoặc ảnh riêng, hiện trên thanh bên trái khi bấm vào ảnh công ty.${_admin ? ' Trưởng và phó phòng cũng tự sửa được phòng của mình.' : ''}',
      noteGap: 14,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final x in depts)
              Semantics(
                button: true,
                selected: x['id'] == _editDept,
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () => setState(() => _pickDept(x['id'] as int)),
                    child: Container(
                      height: 38,
                      padding: const EdgeInsets.only(left: 6, right: 12),
                      decoration: BoxDecoration(
                        color: x['id'] == _editDept ? mix(n.acc, .14, n.card2) : n.card2,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: x['id'] == _editDept ? n.acc : n.line),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Dav(s, x, size: 26, radius: 7),
                          const SizedBox(width: 8),
                          Flexible(child: Text('${x['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: n.tx))),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        if (d != null && dr != null)
          Container(
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.only(top: 14),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: n.line))),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 18,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Dav(s, {...d, 'icon': dr['icon'], 'color': dr['color']}, size: 92, radius: 24),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Btn(d['image'] != null ? 'Đổi ảnh phòng ban' : 'Dùng ảnh riêng', icon: 'image', iconSize: 18, onTap: () => _pick('dept-image', d['id'] as int)),
                        if (d['image'] != null) ...[
                          const SizedBox(height: 8),
                          Btn('Bỏ ảnh, dùng biểu tượng', icon: 'trash', iconSize: 18, kind: BtnKind.danger, onTap: () => _run(() => s.api.post('/api/departments/${d['id']}/profile', {'image': null}))),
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
                if (_admin) _field('Tên phòng ban', TextField(controller: _dname, maxLength: 60, style: hrInputText.copyWith(color: n.tx), decoration: hrInput(context))),
                _field(
                  'Biểu tượng',
                  Align(
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: LayoutBuilder(
                        builder: (context, c) {
                          final k = ((c.maxWidth + 6) / 48).floor().clamp(1, 40);
                          final w = (c.maxWidth - 6 * (k - 1)) / k;
                          return Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final ic in deptIcons)
                                Semantics(
                                  button: true,
                                  selected: ic == dr['icon'],
                                  label: ic,
                                  child: MouseRegion(
                                    cursor: SystemMouseCursors.click,
                                    child: GestureDetector(
                                      onTap: () => setState(() => dr['icon'] = ic),
                                      child: Container(
                                        width: w,
                                        height: 42,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: ic == dr['icon'] ? mix(n.acc, .12, n.bg) : n.bg,
                                          borderRadius: BorderRadius.circular(10),
                                          border: Border.all(color: ic == dr['icon'] ? n.acc : n.line),
                                        ),
                                        child: NeoIcon(ic, size: 20, color: ic == dr['icon'] ? n.acct : n.mut),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
                _field(
                  'Màu nền',
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [for (final col in deptColors) Swatch(hexColor(col), on: col == dr['color'], label: 'Màu $col', onTap: () => setState(() => dr['color'] = col))],
                  ),
                ),
                if (_admin && d['kind'] != 'leadership')
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(padding: const EdgeInsets.only(top: 2), child: hrCheck(context, _contracts ?? false, (v) => setState(() => _contracts = v))),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Phòng này dùng Hợp đồng', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, height: 1.5, color: n.tx)),
                              Text('Nhân viên phòng thấy mục Hợp đồng, tạo và theo dõi hợp đồng bán hàng. Ban lãnh đạo và quản trị viên luôn thấy.', style: TextStyle(color: n.mut, fontSize: 11.7, height: 1.5)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 16),
                Align(alignment: Alignment.centerLeft, child: Btn('Lưu phòng ban', kind: BtnKind.primary, onTap: _saveDept)),
              ],
            ),
          ),
      ],
    );
  }
}
