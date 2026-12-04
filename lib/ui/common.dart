import 'package:material_ui/material_ui.dart';

import '../store.dart';
import '../theme.dart';

/// Ảnh đại diện: ảnh trên máy chủ (gửi kèm cookie phiên), không có thì chữ cái đầu trên nền màu riêng.
class Avatar extends StatelessWidget {
  const Avatar(this.store, this.user, {super.key, this.size = 36, this.online});
  final Store store;
  final User user;
  final double size;
  final bool? online;

  static const _tints = [Color(0xFFD0313A), Color(0xFF2F6BFF), Color(0xFF11845A), Color(0xFF8E44AD), Color(0xFFE67E22), Color(0xFF16A085), Color(0xFFC0392B), Color(0xFF34495E)];

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final words = user.name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final initials = words.isEmpty ? '?' : (words.length == 1 ? words.first[0] : words.first[0] + words.last[0]).toUpperCase();
    final tint = _parseColor(user.color) ?? _tints[user.id % _tints.length];
    final face = ClipOval(
      child: SizedBox.square(
        dimension: size,
        child: user.avatar != null
            ? Image.network(store.api.abs(user.avatar!), headers: store.api.authHeaders, fit: BoxFit.cover, errorBuilder: (_, _, _) => _letters(initials, tint))
            : _letters(initials, tint),
      ),
    );
    if (online == null) return face;
    final dot = size * .3;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        children: [
          face,
          Positioned(
            right: -1,
            bottom: -1,
            child: Container(
              width: dot,
              height: dot,
              decoration: BoxDecoration(
                color: online! ? n.good : n.faint,
                shape: BoxShape.circle,
                border: Border.all(color: n.side, width: 2),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _letters(String t, Color c) => ColoredBox(
    color: c,
    child: Center(
      child: Text(
        t,
        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: size * .38),
      ),
    ),
  );

  static Color? _parseColor(String? s) {
    if (s == null || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(s)) return null;
    return Color(int.parse('FF${s.substring(1)}', radix: 16));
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

String hhmm(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String dayLabel(DateTime t) {
  final now = DateTime.now();
  final d = DateTime(t.year, t.month, t.day);
  final today = DateTime(now.year, now.month, now.day);
  if (d == today) return 'Hôm nay';
  if (d == today.subtract(const Duration(days: 1))) return 'Hôm qua';
  return '${t.day}/${t.month}/${t.year}';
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
