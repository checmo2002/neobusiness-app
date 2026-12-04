import 'dart:io' show Platform;

import 'package:cross_file/cross_file.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Kéo thả tệp từ máy tính (Windows, macOS, Linux); điện thoại dùng nút đính kèm.
bool get desktopDrop => Platform.isWindows || Platform.isMacOS || Platform.isLinux;

/// Vùng nhận tệp kéo thả, phủ khung "Thả tệp vào đây…" khi đang kéo qua (#main.dropping của web).
/// Thư mục bị bỏ qua (web cũng chỉ nhận tệp).
class DropZone extends StatefulWidget {
  const DropZone({super.key, required this.enabled, required this.label, required this.onFiles, required this.child});
  final bool enabled;
  final String label;
  final void Function(List<XFile> files) onFiles;
  final Widget child;
  @override
  State<DropZone> createState() => _DropZoneState();
}

class _DropZoneState extends State<DropZone> {
  bool _over = false;

  void _set(bool v) {
    if (v != _over && mounted) setState(() => _over = v);
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    // trang khác / hộp thoại đang đè lên thì không nhận (DropTarget vẫn nghe dù bị che)
    final on = widget.enabled && desktopDrop && (ModalRoute.of(context)?.isCurrent ?? true);
    return DropTarget(
      enable: on,
      onDragEntered: (_) => _set(true),
      onDragExited: (_) => _set(false),
      onDragDone: (d) {
        _set(false);
        final files = d.files.where((f) => f is! DropItemDirectory).toList();
        if (files.length < d.files.length) ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Chưa gửi được cả thư mục, hãy chọn các tệp bên trong')));
        if (files.isNotEmpty) widget.onFiles(files);
      },
      child: Stack(fit: StackFit.passthrough, children: [
        widget.child,
        if (_over && on)
          Positioned.fill(
            child: IgnorePointer(
              child: Container(
                margin: const EdgeInsets.all(12),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Color.alphaBlend(n.acc.withValues(alpha: .10), Colors.black.withValues(alpha: .35)),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: n.acc, width: 3),
                ),
                child: Text(widget.label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white)),
              ),
            ),
          ),
      ]),
    );
  }
}
