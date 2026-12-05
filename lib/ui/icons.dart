import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import 'icon_paths.dart';

/// Biểu tượng nét của web: `icon(n, s)` trong app.js (viewBox 24, nét 1.8, đầu tròn, màu theo chữ).
class NeoIcon extends StatelessWidget {
  const NeoIcon(this.name, {super.key, this.size = 20, this.color, this.stroke = 1.8});
  final String name;
  final double size;
  final Color? color;
  final double stroke;

  @override
  Widget build(BuildContext context) {
    final c = color ?? IconTheme.of(context).color ?? DefaultTextStyle.of(context).style.color ?? const Color(0xFFFFFFFF);
    final hex = '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    final body = neoIconPaths[name] ?? neoIconPaths['folder']!;
    return SvgPicture.string(
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="$hex" stroke-width="$stroke" stroke-linecap="round" stroke-linejoin="round" opacity="${c.a}">$body</svg>',
      width: size,
      height: size,
    );
  }
}

/// Dấu NeoBusiness (bex-mark.svg) tô một màu, như `.mark` (mask + currentColor) của web.
class NeoMark extends StatelessWidget {
  const NeoMark({super.key, this.size = 24, this.color});
  final double size;
  final Color? color;
  @override
  Widget build(BuildContext context) => SvgPicture.asset(
    'assets/brand/bex-mark.svg',
    width: size,
    height: size,
    colorFilter: ColorFilter.mode(color ?? IconTheme.of(context).color ?? const Color(0xFFFFFFFF), BlendMode.srcIn),
  );
}
