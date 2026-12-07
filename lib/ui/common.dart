import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../store.dart';
import '../theme.dart';
import 'company_settings.dart' show deptColorOf, guessDeptIcon, hexColor;
import 'icons.dart';

/// Màu nền ảnh đại diện chữ cái (AV của web), chọn theo id.
const avColors = [Color(0xFF5B7CFA), Color(0xFF2FB6A3), Color(0xFFE0884F), Color(0xFFB67AE8), Color(0xFFD9607A), Color(0xFF6AA84F), Color(0xFFC9A227), Color(0xFF4AA3D9)];

/// Chữ cái đầu: chữ đầu của từ đầu + chữ đầu của từ cuối (initials() của web).
String initials(String? name) {
  final w = (name == null || name.trim().isEmpty ? '?' : name.trim()).split(RegExp(r'\s+'));
  return (w.first.characters.first + (w.length > 1 ? w.last.characters.first : '')).toUpperCase();
}

/// Ảnh đại diện tròn, giống hệt `avatar(u, size, dot)` của web: ảnh trên máy chủ (gửi kèm cookie phiên),
/// không có thì chữ cái đầu trắng 600 trên nền AV[id % 8]. [online] khác null thì có chấm trạng thái 11px.
class Avatar extends StatelessWidget {
  const Avatar(this.store, this.user, {super.key, this.size = 36, this.online, this.dotBorder});
  final Store store;
  final User user;
  final double size;
  final bool? online;

  /// Màu viền chấm trạng thái = màu nền chỗ đặt ảnh (web: --side; thẻ cá nhân: --card2).
  final Color? dotBorder;

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final tint = avColors[user.id % avColors.length];
    final letters = ColoredBox(
      color: tint,
      child: Center(
        child: Text(
          initials(user.name),
          maxLines: 1,
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: (size / 2.6).roundToDouble().clamp(10, 999), height: 1),
        ),
      ),
    );
    final face = ClipOval(
      child: SizedBox.square(
        dimension: size,
        child: user.avatar != null ? Image.network(store.api.abs(user.avatar!), headers: store.api.authHeaders, fit: BoxFit.cover, errorBuilder: (_, _, _) => letters) : letters,
      ),
    );
    if (online == null) return face;
    return SizedBox.square(
      dimension: size,
      child: Stack(clipBehavior: Clip.none, children: [
        face,
        Positioned(right: -1, bottom: -1, child: StatusDot(online!, border: dotBorder ?? n.side)),
      ]),
    );
  }
}

/// Chấm trạng thái `.av .dot`: 11px, viền 2px màu nền, xanh khi trực tuyến, xám (--neut) khi không.
class StatusDot extends StatelessWidget {
  const StatusDot(this.on, {super.key, this.size = 11, this.borderWidth = 2, this.border});
  final bool on;
  final double size, borderWidth;
  final Color? border;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: on ? n.good : n.neut, shape: BoxShape.circle, border: Border.all(color: border ?? n.side, width: borderWidth)),
    );
  }
}

/// Biểu tượng chức vụ cạnh tên (ROLE + roleIcon() của web). Nhân viên thì không có (trả về khoảng trống).
const roleStyles = {
  'chu_tich': ('crown', Color(0xFFFFE27A), Color(0xFFD99A00)),
  'pho_chu_tich': ('crown', Color(0xFFF4F6FA), Color(0xFF9AA5B5)),
  'tong_giam_doc': ('star', Color(0xFFD9BCFF), Color(0xFF7C4DEB)),
  'pho_tong_giam_doc': ('star', Color(0xFFC7D4FF), Color(0xFF5B6EE8)),
  'thanh_vien_bld': ('shieldStar', Color(0xFFA6F2DF), Color(0xFF0F9A82)),
  'truong_phong': ('gem', Color(0xFFA8DCFF), Color(0xFF1F7FE0)),
  'pho_phong': ('gem', Color(0xFFCBE9FF), Color(0xFF4D9AD6)),
  'truong_nhom': ('flag', Color(0xFFC2F2B2), Color(0xFF36994A)),
};

class RoleIcon extends StatelessWidget {
  const RoleIcon(this.position, {super.key, this.size = 16});
  final String? position;
  final double size;
  @override
  Widget build(BuildContext context) {
    final r = roleStyles[position];
    if (r == null) return const SizedBox.shrink();
    final round = position == 'chu_tich' || position == 'pho_chu_tich';
    return Tooltip(
      message: positions[position] ?? '',
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: round ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: round ? null : BorderRadius.circular(5),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [r.$2, r.$3]),
          boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 2, offset: Offset(0, 1))],
        ),
        child: NeoIcon(r.$1, size: (size * .68).roundToDouble(), stroke: 2.6, color: position == 'pho_chu_tich' ? const Color(0xFF4A5568) : Colors.white),
      ),
    );
  }
}

/// Ảnh / biểu tượng phòng ban, như `deptAvatar(d, size)` của web (.dav: bo 12, biểu tượng trắng nét 2, cỡ 50%).
class Dav extends StatelessWidget {
  const Dav(this.store, this.d, {super.key, this.size = 40, this.radius = 12});
  final Store store;
  final Map d;
  final double size, radius;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    clipBehavior: Clip.antiAlias,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: hexColor(deptColorOf(d)), borderRadius: BorderRadius.circular(radius)),
    child: d['image'] != null
        ? Image.network(store.api.abs(d['image'] as String), headers: store.api.authHeaders, fit: BoxFit.cover, width: size, height: size)
        : NeoIcon(d['icon'] as String? ?? guessDeptIcon(d), size: (size * .5).roundToDouble(), stroke: 2, color: Colors.white),
  );
}

/// Ảnh công ty, như `coFace(c, size)` của web (.cav: bo 14, nền --card2, chữ 700 cỡ size/3.1; có màu nhấn thì nền màu đó chữ trắng).
class Cav extends StatelessWidget {
  const Cav(this.store, this.c, {super.key, this.size = 44, this.radius = 14});
  final Store store;
  final Map c;
  final double size, radius;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final accent = c['accent'] is String ? hexColor(c['accent'], n.card2) : null;
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: accent ?? n.card2, borderRadius: BorderRadius.circular(radius)),
      child: c['avatar'] != null
          ? Image.network(store.api.abs(c['avatar'] as String), headers: store.api.authHeaders, fit: BoxFit.cover, width: size, height: size)
          : Text(initials(c['name'] as String?), style: TextStyle(fontWeight: FontWeight.w700, fontSize: (size / 3.1).roundToDouble(), color: accent != null ? Colors.white : n.tx, height: 1)),
    );
  }
}

/// Tích xác minh công ty (badgeIcon() của web): con dấu răng cưa màu vàng / xanh / đỏ / xám, dấu tích trắng.
class VerifiedBadge extends StatelessWidget {
  const VerifiedBadge(this.c, {super.key, this.size = 16});
  final Map c;
  final double size;
  static const _fill = {
    'gold': ['#FFF1A8', '#F5C400', '#B67800'],
    'blue': ['#8EDBFF', '#1D9BF0', '#0757AA'],
    'red': ['#FF9B80', '#E8192F', '#76041D'],
    'grey': ['#EEF2F6', '#9CA6B4', '#566170'],
  };
  static const _seal = 'M12 1.2l2.7 2 3.3-.3 1.1 3.1 2.8 1.9-1 3.2 1 3.2-2.8 1.9-1.1 3.1-3.3-.2L12 22.8l-2.7-2-3.3.2-1.1-3.1-2.8-1.9 1-3.2-1-3.2 2.8-1.9 1.1-3.1 3.3.3z';
  @override
  Widget build(BuildContext context) {
    final f = _fill[c['badge']];
    if (f == null) return const SizedBox.shrink();
    return Tooltip(
      message: 'Đã xác minh · ${c['badgeName'] ?? ''}',
      child: SvgPicture.string(
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><defs>'
        '<linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="${f[0]}"/><stop offset=".5" stop-color="${f[1]}"/><stop offset="1" stop-color="${f[2]}"/></linearGradient>'
        '<linearGradient id="h" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#fff" stop-opacity=".7"/><stop offset=".55" stop-color="#fff" stop-opacity="0"/></linearGradient>'
        '<clipPath id="c"><path d="$_seal"/></clipPath></defs>'
        '<path fill="url(#g)" d="$_seal"/><path d="$_seal" fill="none" stroke="${f[2]}" stroke-opacity=".55" stroke-width=".7"/>'
        '<g clip-path="url(#c)"><ellipse cx="12" cy="6.5" rx="9" ry="6" fill="url(#h)"/></g>'
        '<path d="m7.8 12.4 2.9 2.9 5.6-6.1" fill="none" stroke="${f[2]}" stroke-opacity=".5" stroke-width="3.4" stroke-linecap="round" stroke-linejoin="round" transform="translate(0 .6)"/>'
        '<path d="m7.8 12.4 2.9 2.9 5.6-6.1" fill="none" stroke="#fff" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/></svg>',
        width: size,
        height: size,
      ),
    );
  }
}

/// Nút biểu tượng nhỏ `.ib` của web: 32×32 (xs: 24), bo 8, màu --mut; rê chuột nền --card2 chữ --tx.
class Ib extends StatefulWidget {
  const Ib(this.icon, {super.key, required this.tip, required this.onTap, this.size = 32, this.iconSize = 18, this.color, this.hoverColor, this.bg});
  final String icon, tip;
  final VoidCallback? onTap;
  final double size, iconSize;
  final Color? color, hoverColor, bg;
  @override
  State<Ib> createState() => _IbState();
}

class _IbState extends State<Ib> {
  bool _h = false;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Tooltip(
      message: widget.tip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _h = true),
        onExit: (_) => setState(() => _h = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            width: widget.size,
            height: widget.size,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: widget.bg ?? (_h ? n.card2 : null), borderRadius: BorderRadius.circular(8)),
            child: NeoIcon(widget.icon, size: widget.iconSize, color: _h ? (widget.hoverColor ?? n.tx) : (widget.color ?? n.mut)),
          ),
        ),
      ),
    );
  }
}

/// Logo chữ "NeoBusiness": Neo đậm + Business vừa (quy tắc thương hiệu).
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.size = 22});
  final double size;
  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: 'Neo',
          style: TextStyle(fontWeight: FontWeight.w800, color: context.neo.acc),
        ),
        const TextSpan(
          text: 'Business',
          style: TextStyle(fontWeight: FontWeight.w500),
        ),
      ],
    ),
    style: TextStyle(fontSize: size, letterSpacing: -.3),
  );
}

/// Tự đặt con trỏ vào ô nhập khi mở form: chỉ trên máy tính. Điện thoại thì không (bàn phím bật lên che nửa form).
bool get autoKeyboard => defaultTargetPlatform != TargetPlatform.android && defaultTargetPlatform != TargetPlatform.iOS;

String hhmm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String _p2(int v) => v.toString().padLeft(2, '0');

/// Ngày chung của cả app: "05/12", thêm năm khi khác năm nay ("05/12/2025"). Không dùng "05-12" (dễ đọc thành tháng 5).
String dayMonth(DateTime t) => '${_p2(t.day)}/${_p2(t.month)}${t.year != DateTime.now().year ? '/${t.year}' : ''}';

/// Ngày giờ chung của cả app: "05/12 17:30" (khác năm: "05/12/2025 17:30").
String fmtWhen(DateTime t) => '${dayMonth(t)} ${hhmm(t)}';

String dayLabel(DateTime t) {
  final now = DateTime.now();
  final d = DateTime(t.year, t.month, t.day);
  final today = DateTime(now.year, now.month, now.day);
  if (d == today) return 'Hôm nay';
  if (d == today.subtract(const Duration(days: 1))) return 'Hôm qua';
  return dayMonth(t);
}

/// Bỏ dấu tiếng Việt, chữ thường: để tìm "huy" ra "Nguyễn Quốc Huy".
String foldVi(String s) {
  const a = 'àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ';
  const b = 'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd';
  final buf = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    final i = a.indexOf(ch);
    buf.write(i < 0 ? ch : b[i]);
  }
  return buf.toString();
}

/// Chức vụ (giống web).
const positions = {
  'chu_tich': 'Chủ tịch', 'pho_chu_tich': 'Phó Chủ tịch', 'tong_giam_doc': 'Tổng Giám đốc', 'pho_tong_giam_doc': 'Phó Tổng Giám đốc', 'thanh_vien_bld': 'Thành viên Ban lãnh đạo',
  'truong_phong': 'Trưởng phòng', 'pho_phong': 'Phó phòng', 'truong_nhom': 'Trưởng nhóm', 'nhan_vien': 'Nhân viên',
};

/// Nhãn "AI" cho tài khoản trợ lý (Neox, `bot: true`), để không lẫn với người thật.
class AiTag extends StatelessWidget {
  const AiTag({super.key, this.small = false});
  final bool small;
  @override
  Widget build(BuildContext context) {
    final fs = small ? 9.5 : 10.5;
    return Tooltip(
      message: 'Trợ lý AI, không phải người thật',
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: small ? 4 : 5, vertical: 1),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFF7C5CFF), Color(0xFF2FB8E8)]),
          borderRadius: BorderRadius.circular(5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 2,
          children: [
            NeoIcon('sparkle', size: fs + 1.5, color: Colors.white, stroke: 2.2),
            Text('AI', style: TextStyle(fontSize: fs, height: 1.25, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: .3)),
          ],
        ),
      ),
    );
  }
}

/// Dải cuộn ngang (thanh tab) có bóng mờ ở mép còn nội dung, để biết là kéo ngang được.
class HScrollFade extends StatefulWidget {
  const HScrollFade({super.key, required this.child});
  final Widget child;
  @override
  State<HScrollFade> createState() => _HScrollFadeState();
}

class _HScrollFadeState extends State<HScrollFade> {
  bool _l = false, _r = false;

  bool _on(ScrollMetrics m) {
    final l = m.pixels > 1, r = m.pixels < m.maxScrollExtent - 1;
    if (l != _l || r != _r) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {
            _l = l;
            _r = r;
          });
        }
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollMetricsNotification>(
    onNotification: (x) => _on(x.metrics),
    child: NotificationListener<ScrollNotification>(
      onNotification: (x) => _on(x.metrics),
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (r) {
          final f = r.width > 0 ? (32 / r.width).clamp(0.0, .5) : 0.0;
          return LinearGradient(colors: [_l ? Colors.transparent : Colors.black, Colors.black, Colors.black, _r ? Colors.transparent : Colors.black], stops: [0, f, 1 - f, 1]).createShader(r);
        },
        child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: widget.child),
      ),
    ),
  );
}
