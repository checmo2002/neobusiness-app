import 'package:material_ui/material_ui.dart';

/// Màu thương hiệu NeoBusiness v3 (claude/thuong-hieu-neobusiness.md), khớp biến CSS của web.
class Neo extends ThemeExtension<Neo> {
  const Neo({
    required this.bg,
    required this.rail,
    required this.side,
    required this.card,
    required this.card2,
    required this.line,
    required this.tx,
    required this.mut,
    required this.faint,
    required this.acc,
    required this.acct,
    required this.good,
    required this.warn,
    required this.bad,
    required this.neut,
    required this.titlebar,
    required this.isDark,
  });
  final Color bg, rail, side, card, card2, line, tx, mut, faint, acc, acct, good, warn, bad, neut;

  /// Thanh tiêu đề riêng của app máy tính (`.titlebar` của web; sáng: #E6EAF0).
  final Color titlebar;
  final bool isDark;

  // Giống hệt html.t-dark / html.t-light trong public/style.css
  static const dark = Neo(
    bg: Color(0xFF0E1014),
    rail: Color(0xFF08090C),
    side: Color(0xFF14171D),
    card: Color(0xFF1A1E26),
    card2: Color(0xFF20252F),
    line: Color(0xFF272C37),
    tx: Color(0xFFE8EAEE),
    mut: Color(0xFFA3ABB9),
    faint: Color(0xFF8A93A3),
    acc: Color(0xFFD0313A),
    acct: Color(0xFFFF8A8F),
    good: Color(0xFF3DD68C),
    warn: Color(0xFFF5B84A),
    bad: Color(0xFFFF7070),
    neut: Color(0xFF4A5263),
    titlebar: Color(0xFF08090C),
    isDark: true,
  );
  static const light = Neo(
    bg: Color(0xFFF4F6F9),
    rail: Color(0xFFFFFFFF),
    side: Color(0xFFFFFFFF),
    card: Color(0xFFFFFFFF),
    card2: Color(0xFFEDF0F4),
    line: Color(0xFFE0E4EA),
    tx: Color(0xFF141922),
    mut: Color(0xFF556070),
    faint: Color(0xFF657082),
    acc: Color(0xFFB3202A),
    acct: Color(0xFF9E1B24),
    good: Color(0xFF11845A),
    warn: Color(0xFFA35F00),
    bad: Color(0xFFCF3636),
    neut: Color(0xFF6B7584),
    titlebar: Color(0xFFE6EAF0),
    isDark: false,
  );

  /// `color-mix(in srgb, a p%, b)` của CSS.
  static Color mix(Color a, double p, Color b) => Color.lerp(b, a, p)!;

  /// Nền "đang chọn" màu đỏ: color-mix(in srgb, var(--acc) 18%, transparent).
  Color accSoft([double p = .18]) => acc.withValues(alpha: p);

  @override
  Neo copyWith() => this;
  @override
  Neo lerp(Neo? other, double t) => t < .5 ? this : (other ?? this);
}

extension NeoOf on BuildContext {
  Neo get neo => Theme.of(this).extension<Neo>()!;
}

ThemeData buildTheme(Brightness b) {
  final n = b == Brightness.dark ? Neo.dark : Neo.light;
  final base = ThemeData(
    brightness: b,
    useMaterial3: true,
    fontFamily: 'BeVietnamPro',
    colorScheme: ColorScheme.fromSeed(
      seedColor: n.acc,
      brightness: b,
      primary: n.acc,
      onPrimary: Colors.white,
      surface: n.card,
      onSurface: n.tx,
      onSurfaceVariant: n.mut,
      surfaceContainerHighest: n.card2,
      outline: n.line,
      outlineVariant: n.line,
      error: n.bad,
    ),
  );
  final r10 = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
  const btnText = TextStyle(fontFamily: 'BeVietnamPro', fontSize: 14, fontWeight: FontWeight.w600);
  // .btn: cao 40, đệm 0 16, bo 10, viền --line, nền --card2, chữ 14/600
  final btn = ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(Size(0, 40)),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 16)),
    shape: WidgetStatePropertyAll(r10),
    textStyle: const WidgetStatePropertyAll(btnText),
    backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.hovered) ? Neo.mix(Colors.white, .06, n.card2) : n.card2),
    foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled) ? n.tx.withValues(alpha: .6) : n.tx),
    side: WidgetStatePropertyAll(BorderSide(color: n.line)),
    overlayColor: const WidgetStatePropertyAll(Colors.transparent),
    elevation: const WidgetStatePropertyAll(0),
    iconSize: const WidgetStatePropertyAll(18),
  );
  final border = OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: n.line));
  final menuShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: n.line));
  // line-height "normal" của CSS với Be Vietnam Pro = (ascent + descent) / em = 1.265; Material 3 mặc định cao hơn (1.43…)
  TextStyle? lh(TextStyle? x) => x?.copyWith(height: 1.265);
  final t0 = base.textTheme.apply(bodyColor: n.tx, displayColor: n.tx, fontFamily: 'BeVietnamPro');
  final text = t0.copyWith(
    displayLarge: lh(t0.displayLarge),
    displayMedium: lh(t0.displayMedium),
    displaySmall: lh(t0.displaySmall),
    headlineLarge: lh(t0.headlineLarge),
    headlineMedium: lh(t0.headlineMedium),
    headlineSmall: lh(t0.headlineSmall),
    titleLarge: lh(t0.titleLarge),
    titleMedium: lh(t0.titleMedium),
    titleSmall: lh(t0.titleSmall),
    bodyLarge: lh(t0.bodyLarge),
    bodyMedium: lh(t0.bodyMedium),
    bodySmall: lh(t0.bodySmall),
    labelLarge: lh(t0.labelLarge),
    labelMedium: lh(t0.labelMedium),
    labelSmall: lh(t0.labelSmall),
  );
  return base.copyWith(
    scaffoldBackgroundColor: n.bg,
    canvasColor: n.bg,
    extensions: [n],
    dividerColor: n.line,
    dividerTheme: DividerThemeData(color: n.line, thickness: 1, space: 1),
    hoverColor: n.card2,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    // body của web: 15px; ô nhập: 16px
    textTheme: text.copyWith(
      bodyMedium: text.bodyMedium?.copyWith(fontSize: 15),
      bodyLarge: text.bodyLarge?.copyWith(fontSize: 16),
    ),
    iconTheme: IconThemeData(color: n.mut, size: 20),
    // .input: cao 44, bo 10, viền --line, nền --bg, đệm 0 14, chữ 16; đang gõ: viền màu chữ 45%
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: n.bg,
      isDense: true,
      border: border,
      enabledBorder: border,
      disabledBorder: border,
      focusedBorder: border.copyWith(borderSide: BorderSide(color: n.tx.withValues(alpha: .45), width: 2)),
      errorBorder: border.copyWith(borderSide: BorderSide(color: n.bad)),
      focusedErrorBorder: border.copyWith(borderSide: BorderSide(color: n.bad, width: 2)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      hintStyle: TextStyle(color: n.faint, fontSize: 16),
      labelStyle: TextStyle(color: n.mut, fontSize: 13, fontWeight: FontWeight.w700),
      floatingLabelStyle: TextStyle(color: n.mut, fontWeight: FontWeight.w700),
      prefixIconColor: n.faint,
      suffixIconColor: n.faint,
    ),
    // .btn.primary
    filledButtonTheme: FilledButtonThemeData(
      style: btn.copyWith(
        backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled) ? n.acc.withValues(alpha: .6) : s.contains(WidgetState.hovered) ? Neo.mix(Colors.white, .06, n.acc) : n.acc),
        foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled) ? Colors.white.withValues(alpha: .7) : Colors.white),
        side: const WidgetStatePropertyAll(BorderSide.none),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(style: btn),
    textButtonTheme: TextButtonThemeData(style: btn),
    elevatedButtonTheme: ElevatedButtonThemeData(style: btn),
    // .ib: 32×32, bo 8, màu --mut; rê chuột: nền --card2, chữ --tx
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
        foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.hovered) ? n.tx : n.mut),
        backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.hovered) ? n.card2 : null),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
    ),
    // .modal-card: nền --card, viền --line, bo 16, tối đa 460 ngang, đệm 20; nền mờ rgba(0,0,0,.55)
    dialogTheme: DialogThemeData(
      backgroundColor: n.card,
      surfaceTintColor: Colors.transparent,
      elevation: 24,
      shadowColor: Colors.black.withValues(alpha: .4),
      barrierColor: Colors.black.withValues(alpha: .55),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: n.line)),
      titleTextStyle: TextStyle(fontFamily: 'BeVietnamPro', fontSize: 18, fontWeight: FontWeight.w700, color: n.tx),
      contentTextStyle: TextStyle(fontFamily: 'BeVietnamPro', fontSize: 15, color: n.tx),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
    ),
    // .toast: nền --tx, chữ --bg, bo 12, 14/600, nổi giữa đáy cách 24
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: n.tx,
      contentTextStyle: TextStyle(fontFamily: 'BeVietnamPro', color: n.bg, fontSize: 14, fontWeight: FontWeight.w600),
      actionTextColor: n.acc,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      elevation: 8,
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(color: n.card, borderRadius: BorderRadius.circular(10), border: Border.all(color: n.line), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .3), blurRadius: 28, offset: const Offset(0, 10))]),
      textStyle: TextStyle(fontFamily: 'BeVietnamPro', color: n.tx, fontSize: 12),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      waitDuration: const Duration(milliseconds: 500),
    ),
    // .switch: tắt nền --neut, bật nền --good, nút tròn trắng
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? n.good : n.neut),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      thumbIcon: const WidgetStatePropertyAll(null),
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? n.acc : Colors.transparent),
      checkColor: const WidgetStatePropertyAll(Colors.white),
      side: BorderSide(color: n.line, width: 2),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
    ),
    radioTheme: RadioThemeData(fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? n.acc : n.mut)),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: n.acc, linearTrackColor: n.card2),
    sliderTheme: SliderThemeData(activeTrackColor: n.acc, thumbColor: n.acc, inactiveTrackColor: n.card2),
    // thanh cuộn: mảnh, bo tròn, màu chữ 18% (rê chuột 32%)
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll(4),
      radius: const Radius.circular(10),
      crossAxisMargin: 3,
      mainAxisMargin: 3,
      minThumbLength: 40,
      thumbColor: WidgetStateProperty.resolveWith((s) => n.tx.withValues(alpha: s.contains(WidgetState.dragged) ? .32 : s.contains(WidgetState.hovered) ? .32 : .18)),
    ),
    // .chip: bo tròn hẳn, 12/600, nền --card2, chữ --mut
    chipTheme: ChipThemeData(
      backgroundColor: n.card2,
      selectedColor: n.accSoft(),
      side: BorderSide.none,
      shape: const StadiumBorder(),
      labelStyle: TextStyle(fontFamily: 'BeVietnamPro', fontSize: 12, fontWeight: FontWeight.w600, color: n.mut),
      padding: const EdgeInsets.symmetric(horizontal: 4),
    ),
    // menu nổi (.rmore / .umenu): nền --card, viền --line, bo 12–14
    popupMenuTheme: PopupMenuThemeData(
      color: n.card,
      surfaceTintColor: Colors.transparent,
      shape: menuShape,
      elevation: 12,
      textStyle: TextStyle(fontFamily: 'BeVietnamPro', fontSize: 14, color: n.tx),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(n.card),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(menuShape),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(6)),
      ),
    ),
    dropdownMenuTheme: DropdownMenuThemeData(
      menuStyle: MenuStyle(backgroundColor: WidgetStatePropertyAll(n.card), surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent), shape: WidgetStatePropertyAll(menuShape)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: n.card,
      surfaceTintColor: Colors.transparent,
      modalBarrierColor: Colors.black.withValues(alpha: .45),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      dragHandleColor: n.line,
      dragHandleSize: const Size(38, 5),
    ),
    listTileTheme: ListTileThemeData(iconColor: n.mut, textColor: n.tx, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
    cardTheme: CardThemeData(
      color: n.card,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: n.line)),
      margin: EdgeInsets.zero,
    ),
    appBarTheme: AppBarTheme(backgroundColor: n.bg, foregroundColor: n.tx, surfaceTintColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0),
    textSelectionTheme: TextSelectionThemeData(cursorColor: n.tx, selectionColor: n.acc.withValues(alpha: .35), selectionHandleColor: n.acc),
  );
}
