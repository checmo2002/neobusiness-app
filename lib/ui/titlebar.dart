// Thanh tiêu đề riêng của app máy tính, giống `.titlebar` + `deskBar` của app Electron cũ:
// cao 32, nền màu cột trái, biểu tượng 16px + tên cửa sổ, nút cập nhật bên phải, nút thu nhỏ / phóng to / đóng kiểu Windows.
// window_manager 0.7 có API mới; dùng lớp tương thích 0.5 (legacy.dart) vì nó tìm được cửa sổ đang ẩn lúc khởi động trên Windows.
// ignore_for_file: deprecated_member_use
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/legacy.dart';

import '../theme.dart';
import '../update.dart';
import 'icons.dart';

/// Windows và macOS tự vẽ thanh tiêu đề (macOS giữ 3 nút đèn của hệ thống). Linux, điện thoại: thanh của hệ thống.
final bool ownTitleBar = !kIsWeb && (Platform.isWindows || Platform.isMacOS) && !Platform.environment.containsKey('FLUTTER_TEST');

/// Gọi trong main() trước runApp: ẩn thanh tiêu đề của hệ thống.
Future<void> initTitleBar() async {
  if (!ownTitleBar) return;
  await windowManager.ensureInitialized();
  await windowManager.setTitleBarStyle(TitleBarStyle.hidden, windowButtonVisibility: Platform.isMacOS);
}

class TitleBar extends StatefulWidget {
  const TitleBar({super.key, required this.title, required this.child, this.show});
  final String title;
  final Widget child;

  /// Bài thử chụp màn hình: ép hiện (mặc định theo [ownTitleBar]).
  final bool? show;
  @override
  State<TitleBar> createState() => _TitleBarState();
}

class _TitleBarState extends State<TitleBar> with WindowListener {
  bool _max = false;
  bool get _on => widget.show ?? ownTitleBar;

  @override
  void initState() {
    super.initState();
    if (!ownTitleBar) return;
    windowManager.addListener(this);
    windowManager.isMaximized().then((v) => mounted ? setState(() => _max = v) : null);
    windowManager.setTitle(widget.title);
    // lần nữa sau khung hình đầu (cửa sổ đã hiện): phòng khi lúc khởi động chưa tìm thấy cửa sổ
    WidgetsBinding.instance.addPostFrameCallback((_) => windowManager.setTitleBarStyle(TitleBarStyle.hidden, windowButtonVisibility: Platform.isMacOS));
  }

  @override
  void didUpdateWidget(TitleBar old) {
    super.didUpdateWidget(old);
    if (ownTitleBar && old.title != widget.title) windowManager.setTitle(widget.title); // tên trên thanh tác vụ
  }

  @override
  void dispose() {
    if (ownTitleBar) windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowMaximize() => setState(() => _max = true);
  @override
  void onWindowUnmaximize() => setState(() => _max = false);
  @override
  void onWindowRestore() => windowManager.isMaximized().then((v) => mounted ? setState(() => _max = v) : null);

  Future<void> _toggleMax() async => await windowManager.isMaximized() ? windowManager.unmaximize() : windowManager.maximize();

  @override
  Widget build(BuildContext context) {
    if (!_on) return widget.child;
    final n = context.neo;
    final mac = !kIsWeb && Platform.isMacOS;
    final sym = n.isDark ? const Color(0xFFA3ABB9) : const Color(0xFF3B4452);
    // nằm trên MaterialApp.builder (ngoài Scaffold): cần Material để có kiểu chữ của theme
    final bar = Material(
      color: n.titlebar,
      child: SizedBox(
        height: 32,
        child: Row(
          children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (_) => windowManager.startDragging(),
                onDoubleTap: _toggleMax,
                child: Padding(
                  padding: EdgeInsets.only(left: mac ? 78 : 12, right: 8),
                  child: Row(
                    children: [
                      ClipRRect(borderRadius: BorderRadius.circular(4), child: SvgPicture.asset('assets/brand/bex-icon.svg', width: 16, height: 16)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: n.mut, fontSize: 12.5, fontWeight: FontWeight.w600, letterSpacing: .2),
                        ),
                      ),
                      ListenableBuilder(listenable: updater, builder: (_, _) => _UpdateButton(n)),
                    ],
                  ),
                ),
              ),
            ),
            if (!mac) ...[
              _Caption(_Glyph.min, sym, onTap: windowManager.minimize),
              _Caption(_max ? _Glyph.restore : _Glyph.max, sym, onTap: _toggleMax),
              _Caption(_Glyph.close, sym, onTap: windowManager.close, close: true),
            ],
          ],
        ),
      ),
    );
    return Column(
      children: [
        bar,
        Expanded(child: widget.child),
      ],
    );
  }
}

/// `.tb-up`: cao 22, bo 6; sẵn sàng thì nền xanh chữ #06291A "Cập nhật x.y.z".
class _UpdateButton extends StatelessWidget {
  const _UpdateButton(this.n);
  final Neo n;
  @override
  Widget build(BuildContext context) {
    final u = updater;
    if (u.version == null && !u.applying) return const SizedBox.shrink();
    final ready = !u.applying;
    const dark = Color(0xFF06291A);
    return MouseRegion(
      cursor: ready ? SystemMouseCursors.click : MouseCursor.defer,
      child: GestureDetector(
        onTap: ready ? u.apply : null,
        child: Tooltip(
          message: ready ? 'Cài bản mới, app tự mở lại sau vài giây' : '',
          child: Container(
            height: 22,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(color: ready ? n.good : n.tx.withValues(alpha: .08), borderRadius: BorderRadius.circular(6)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (ready) ...[const NeoIcon('download', size: 14, color: dark), const SizedBox(width: 5)],
                Text(
                  ready ? 'Cập nhật ${u.version}' : 'Đang cập nhật…',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ready ? dark : n.mut),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _Glyph { min, max, restore, close }

/// Nút điều khiển cửa sổ kiểu Windows: 46×32; rê chuột nền nhạt, nút đóng nền #C42B1C chữ trắng.
class _Caption extends StatefulWidget {
  const _Caption(this.glyph, this.color, {required this.onTap, this.close = false});
  final _Glyph glyph;
  final Color color;
  final VoidCallback onTap;
  final bool close;
  @override
  State<_Caption> createState() => _CaptionState();
}

class _CaptionState extends State<_Caption> {
  bool _h = false, _down = false;
  @override
  Widget build(BuildContext context) {
    const red = Color(0xFFC42B1C);
    final bg = !_h
        ? null
        : widget.close
        ? (_down ? red.withValues(alpha: .9) : red)
        : widget.color.withValues(alpha: _down ? .2 : .12);
    final fg = _h && widget.close ? Colors.white : widget.color;
    return MouseRegion(
      onEnter: (_) => setState(() => _h = true),
      onExit: (_) => setState(() => _h = false),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: widget.onTap,
        child: Container(
          width: 46,
          height: 32,
          color: bg,
          child: CustomPaint(painter: _GlyphPainter(widget.glyph, fg)),
        ),
      ),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.g, this.c);
  final _Glyph g;
  final Color c;
  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..color = c
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    final o = Offset((s.width / 2).floorToDouble() - 5 + .5, (s.height / 2).floorToDouble() - 5 + .5);
    switch (g) {
      case _Glyph.min:
        canvas.drawLine(o + const Offset(0, 5), o + const Offset(10, 5), p);
      case _Glyph.max:
        canvas.drawRect(o & const Size(9, 9), p);
      case _Glyph.restore:
        canvas.drawRect((o + const Offset(0, 2)) & const Size(7, 7), p);
        canvas.drawPath(
          Path()
            ..moveTo(o.dx + 2, o.dy + 2)
            ..lineTo(o.dx + 2, o.dy)
            ..lineTo(o.dx + 9, o.dy)
            ..lineTo(o.dx + 9, o.dy + 7)
            ..lineTo(o.dx + 7, o.dy + 7),
          p,
        );
      case _Glyph.close:
        canvas.drawLine(o, o + const Offset(9, 9), p);
        canvas.drawLine(o + const Offset(9, 0), o + const Offset(0, 9), p);
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) => old.g != g || old.c != c;
}
