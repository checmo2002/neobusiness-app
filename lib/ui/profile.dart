import 'package:material_ui/material_ui.dart';

import '../store.dart';
import '../theme.dart';
import 'common.dart';
import 'icons.dart';

/// Khung dựng lại theo trạng thái rê chuột (:hover của web).
class Hover extends StatefulWidget {
  const Hover({super.key, required this.builder, this.cursor = SystemMouseCursors.click});
  final Widget Function(bool hover) builder;
  final MouseCursor cursor;
  @override
  State<Hover> createState() => _HoverState();
}

class _HoverState extends State<Hover> {
  bool _on = false;
  @override
  Widget build(BuildContext context) => MouseRegion(cursor: widget.cursor, onEnter: (_) => setState(() => _on = true), onExit: (_) => setState(() => _on = false), child: widget.builder(_on));
}

/// Nút biểu tượng của web: `.ib` (32, phẳng) hoặc `.btn.ibtn` ([boxed]: 40, viền, nền card2).
class IconBox extends StatelessWidget {
  const IconBox(this.icon, {super.key, required this.tip, this.onTap, this.size = 32, this.iconSize = 18, this.boxed = false, this.color, this.radius});
  final String icon;
  final String tip;
  final VoidCallback? onTap;
  final double size, iconSize;
  final bool boxed;
  final Color? color;
  final double? radius;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Tooltip(
      message: tip,
      child: Semantics(
        button: true,
        label: tip,
        child: Hover(
          builder: (h) => GestureDetector(
            onTap: onTap,
            child: Container(
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: boxed ? (h ? Color.alphaBlend(Colors.white.withValues(alpha: .06), n.card2) : n.card2) : (h ? n.card2 : null),
                borderRadius: BorderRadius.circular(radius ?? (boxed ? 10 : 8)),
                border: boxed ? Border.all(color: n.line) : null,
              ),
              child: NeoIcon(icon, size: iconSize, color: color ?? (h && !boxed ? n.tx : (boxed ? n.tx : n.mut))),
            ),
          ),
        ),
      ),
    );
  }
}

/// Nút chữ của web: `.btn` (40, viền, nền card2), [small] = `.btn.sm` (32), [primary] = nền màu nhấn chữ trắng, [color] = nền tuỳ chọn.
class WebBtn extends StatelessWidget {
  const WebBtn(this.label, {super.key, this.icon, this.onTap, this.small = false, this.primary = false, this.color, this.fg});
  final String label;
  final String? icon;
  final VoidCallback? onTap;
  final bool small, primary;
  final Color? color, fg;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final bg = color ?? (primary ? n.acc : n.card2);
    final tx = fg ?? (primary || color != null ? Colors.white : n.tx);
    return Semantics(
      button: true,
      child: Hover(
        builder: (h) => GestureDetector(
          onTap: onTap,
          child: Container(
            height: small ? 32 : 40,
            padding: EdgeInsets.symmetric(horizontal: small ? 10 : 16),
            decoration: BoxDecoration(
              color: h ? Color.alphaBlend(Colors.white.withValues(alpha: .06), bg) : bg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: primary || color != null ? Colors.transparent : n.line),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, spacing: 8, children: [
              if (icon != null) NeoIcon(icon!, size: small ? 14 : 16, color: tx),
              Text(label, style: TextStyle(fontSize: small ? 13 : 14, fontWeight: FontWeight.w600, color: tx)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Thẻ hồ sơ một người (showProfile / prof-pop của web): nằm cạnh chỗ vừa bấm, bấm ra ngoài là đóng.
Future<void> showProfile(BuildContext context, Store s, int userId) {
  final box = context.findRenderObject();
  final anchor = box is RenderBox && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : null;
  return showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Đóng',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 160),
    transitionBuilder: (_, a, _, child) => FadeTransition(
      opacity: a,
      child: ScaleTransition(
        scale: Tween(begin: .92, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutBack)),
        child: child,
      ),
    ),
    pageBuilder: (c, _, _) => CustomSingleChildLayout(delegate: _PopAt(anchor), child: _ProfileCard(s, userId)),
  );
}

/// Đặt thẻ bên phải chỗ bấm (hết chỗ thì bên trái), luôn trong màn hình; không có chỗ bấm thì ở giữa.
class _PopAt extends SingleChildLayoutDelegate {
  _PopAt(this.r);
  final Rect? r;
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) => BoxConstraints(maxWidth: (c.maxWidth - 20).clamp(0, 320), minWidth: (c.maxWidth - 20).clamp(0, 320), maxHeight: c.maxHeight - 20);
  @override
  Offset getPositionForChild(Size size, Size child) {
    final r = this.r;
    if (r == null || size.width < 500) return Offset((size.width - child.width) / 2, (size.height - child.height) / 2);
    var x = r.right + 10;
    if (x + child.width > size.width - 10) x = r.left - child.width - 10;
    final y = r.top - 20;
    return Offset(x.clamp(10, size.width - child.width - 10), y.clamp(10, (size.height - child.height - 10).clamp(10, double.infinity)));
  }

  @override
  bool shouldRelayout(_PopAt old) => old.r != r;
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard(this.s, this.userId);
  final Store s;
  final int userId;

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final u = s.userById(userId);
    final me = u.id == s.myId;
    final dept = s.departments.where((d) => d['id'] == u.deptId).firstOrNull;
    final banner = u.j['banner'] as String?;
    final about = (u.j['about'] ?? '') as String;
    final on = s.online.contains(u.id) || me;
    final tint = (u.color != null && RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(u.color!)) ? Color(int.parse('FF${u.color!.substring(1)}', radix: 16)) : avColors[u.id % avColors.length];
    final rc = roleStyles[u.position]?.$3 ?? n.mut;
    // .role-chip (màu chức vụ) / .dept-chip (nền card2)
    Widget chip(Widget lead, String text, {bool role = false}) => Container(
      height: 26,
      padding: const EdgeInsets.fromLTRB(5, 0, 10, 0),
      decoration: BoxDecoration(
        color: role ? rc.withValues(alpha: .14) : n.card2,
        borderRadius: BorderRadius.circular(13),
        border: role ? Border.all(color: rc.withValues(alpha: .30)) : null,
      ),
      child: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
        lead,
        Text(text, style: TextStyle(fontSize: 12, fontWeight: role ? FontWeight.w700 : FontWeight.w600, color: role ? rc : n.mut)),
      ]),
    );
    Text sect(String t) => Text(t.toUpperCase(), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .66, color: n.faint));
    return Material(
      color: n.card,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: n.line)),
      shadowColor: Colors.black,
      elevation: 16,
      child: SingleChildScrollView(
        child: Stack(children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 110,
            child: Container(
              decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [tint, Color.lerp(const Color(0xFF0E1014), tint, .4)!])),
              child: banner != null ? Image.network(s.api.abs(banner), headers: s.api.authHeaders, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox()) : null,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 58, 18, 18), // ảnh đè lên bìa 46px; viền 6px màu thẻ nằm ngoài ảnh
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                decoration: BoxDecoration(shape: BoxShape.circle, color: n.card, border: Border.all(color: n.card, width: 6)),
                child: SizedBox.square(
                  dimension: 84,
                  child: Stack(clipBehavior: Clip.none, children: [
                    Avatar(s, u, size: 84),
                    Positioned(right: -1, bottom: -1, child: StatusDot(on, size: 18, borderWidth: 4, border: n.card)),
                  ]),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const SizedBox(height: 8),
                  Row(spacing: 6, children: [
                    Flexible(child: Text(u.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
                    if (u.bot) const AiTag() else RoleIcon(u.position, size: 20),
                  ]),
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    if (u.bot) chip(NeoIcon('sparkle', size: 14, color: const Color(0xFF8B74FF)), 'Trợ lý AI · không phải người thật')
                    else if (positions[u.position] != null) chip(RoleIcon(u.position), positions[u.position]!, role: true),
                    if (dept != null) chip(Dav(s, dept, size: 16, radius: 5), '${dept['name']}'),
                    if (u.j['isAdmin'] == true) chip(NeoIcon('shield', size: 14, color: n.mut), 'Quản trị'),
                  ]),
                  if (about.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    sect('Giới thiệu'),
                    const SizedBox(height: 4),
                    SelectableText(about, style: const TextStyle(fontSize: 14, height: 1.5)),
                  ],
                  const SizedBox(height: 14),
                  sect('Công ty'),
                  const SizedBox(height: 4),
                  Row(spacing: 6, children: [
                    Cav(s, s.company, size: 20, radius: 6),
                    Flexible(child: Text('${s.company['name'] ?? ''}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
                    VerifiedBadge(s.company, size: 15),
                  ]),
                  if (!u.bot) ...[
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: me
                          ? WebBtn('Sửa hồ sơ', icon: 'edit', onTap: () {
                              Navigator.pop(context);
                              s.go('settings');
                            })
                          : WebBtn('Nhắn tin riêng', icon: 'chat', primary: true, onTap: () async {
                              Navigator.pop(context);
                              s.go('chat');
                              await s.openDmWith(u.id);
                            }),
                    ),
                  ],
                ]),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
