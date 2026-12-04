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
    required this.bad,
  });
  final Color bg, rail, side, card, card2, line, tx, mut, faint, acc, acct, good, bad;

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
    bad: Color(0xFFFF7070),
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
    bad: Color(0xFFCF3636),
  );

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
    colorScheme: ColorScheme.fromSeed(seedColor: n.acc, brightness: b, primary: n.acc, surface: n.card),
  );
  return base.copyWith(
    scaffoldBackgroundColor: n.bg,
    extensions: [n],
    dividerColor: n.line,
    textTheme: base.textTheme.apply(bodyColor: n.tx, displayColor: n.tx),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: n.card2,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: n.acc, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      hintStyle: TextStyle(color: n.faint),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: n.acc,
        foregroundColor: Colors.white,
        minimumSize: const Size(0, 46),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
  );
}
