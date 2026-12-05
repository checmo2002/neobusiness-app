// Mảnh giao diện dùng chung cho Trang chủ, Công việc, Lịch, Đơn từ, Kho file: vẽ đúng các lớp CSS của web
// (public/style.css): .top, .vh-ic, .btn, .ib, .chip, .panel, .seg, .att-tabs, .fl, .search, .modal-card.
import 'package:material_ui/material_ui.dart';

import '../store.dart';
import '../theme.dart';
import 'common.dart' show Ib;
import 'icons.dart';

/// color-mix(in srgb, a p, b) của CSS.
Color mix(Color a, double p, Color b) => Color.lerp(b, a, p)!;

bool isPhone(BuildContext c) => MediaQuery.sizeOf(c).width <= 760;
bool _dark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;

Color warnOf(BuildContext c) => c.neo.warn;

/// header.top: biểu tượng mục (.vh-ic), tiêu đề 18px, dòng phụ 13px, nút bên phải, nút sáng/tối (themeBtn).
class TopBar extends StatelessWidget {
  const TopBar(this.store, this.title, {super.key, this.sub, this.icon, this.actions = const [], this.middle});
  final Store store;
  final String title;
  final String? sub;
  final String? icon;
  final List<Widget> actions;

  /// Thay khối tiêu đề (vd. Trang chủ không có .vh-ic).
  final Widget? middle;

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final phone = isPhone(context);
    final dark = _dark(context);
    return Container(
      constraints: BoxConstraints(minHeight: phone ? 64 : 0),
      padding: phone ? const EdgeInsets.fromLTRB(58, 12, 12, 12) : const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: n.line))),
      child: Row(children: [
        if (icon != null) ...[VhIc(icon!), SizedBox(width: phone ? 6 : 12)],
        Expanded(
          child: middle ??
              Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: phone ? 17 : 18, fontWeight: FontWeight.w700, color: n.tx, height: 1.3)),
                if (sub != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(sub!, maxLines: phone ? 1 : 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: n.mut, height: 1.25)),
                  ),
              ]),
        ),
        for (final a in actions) ...[SizedBox(width: phone ? 6 : 12), a],
        SizedBox(width: phone ? 6 : 12),
        Btn(null, icon: dark ? 'sun' : 'moon', iconSize: 18, square: true, tip: 'Đổi chế độ sáng / tối', onTap: () => store.toggleTheme(dark)),
      ]),
    );
  }
}

/// .vh-ic: ô biểu tượng 38px bo 11, nền xanh nhạt.
class VhIc extends StatelessWidget {
  const VhIc(this.icon, {super.key});
  final String icon;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(color: mix(n.good, .16, n.card2), borderRadius: BorderRadius.circular(11)),
      alignment: Alignment.center,
      child: NeoIcon(icon, size: 20, color: n.good),
    );
  }
}

enum BtnKind { normal, primary, danger, good }

/// .btn (cao 40, bo 10, viền --line, nền --card2, chữ 14/600); .btn.primary; .btn.sm (cao 32); trong .top trên điện thoại cao 36.
class Btn extends StatefulWidget {
  const Btn(this.label, {super.key, this.icon, this.onTap, this.kind = BtnKind.normal, this.small = false, this.square = false, this.iconSize = 16, this.tip, this.block = false, this.height, this.fg});
  final String? label;
  final String? icon;
  final VoidCallback? onTap;
  final BtnKind kind;
  final bool small, square, block;
  final double iconSize;
  final String? tip;
  final double? height;

  /// Màu chữ riêng (vd. a.btn của web lấy màu liên kết --acct).
  final Color? fg;

  const Btn.primary(this.label, {super.key, this.icon, this.onTap, this.small = false, this.block = false, this.height})
      : kind = BtnKind.primary,
        fg = null,
        square = false,
        iconSize = 16,
        tip = null;

  @override
  State<Btn> createState() => _BtnState();
}

class _BtnState extends State<Btn> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final w = widget;
    final phoneTop = isPhone(context) && context.findAncestorWidgetOfExactType<TopBar>() != null && !w.square;
    final h = w.height ?? (w.small ? 32.0 : phoneTop ? 36.0 : 40.0);
    final fs = w.small || phoneTop ? 13.0 : 14.0;
    var bg = switch (w.kind) { BtnKind.primary => n.acc, BtnKind.good => n.good, _ => n.card2 };
    final fg = w.fg ?? switch (w.kind) { BtnKind.primary || BtnKind.good => Colors.white, BtnKind.danger => n.bad, _ => n.tx };
    if (_hover && w.onTap != null) bg = Color.lerp(bg, Colors.white, .05)!;
    final border = w.kind == BtnKind.primary || w.kind == BtnKind.good ? Colors.transparent : n.line;
    final child = Container(
      height: h,
      width: w.square ? h : (w.block ? double.infinity : null),
      padding: w.square ? EdgeInsets.zero : EdgeInsets.symmetric(horizontal: w.small || phoneTop ? 10 : 16),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: border)),
      child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
        if (w.icon != null) NeoIcon(w.icon!, size: w.iconSize, color: fg),
        if (w.icon != null && w.label != null) const SizedBox(width: 8),
        if (w.label != null) Flexible(child: Text(w.label!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: fs, fontWeight: FontWeight.w600, color: fg))),
      ]),
    );
    final b = Semantics(
      button: true,
      label: w.label == null ? w.tip : null,
      child: MouseRegion(
        cursor: w.onTap == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(onTap: w.onTap, child: Opacity(opacity: w.onTap == null ? .6 : 1, child: child)),
      ),
    );
    return w.tip == null ? b : Tooltip(message: w.tip!, child: b);
  }
}

/// .chip (+ .good .acc .warn .bad): viên 12/600.
class WChip extends StatelessWidget {
  const WChip(this.text, {super.key, this.tone, this.color, this.icon});
  final String text;

  /// good / acc / warn / bad
  final String? tone;
  final Color? color;
  final String? icon;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final (bg, fg) = switch (tone) {
      'good' => (n.good.withValues(alpha: .16), n.good),
      'acc' => (n.acc.withValues(alpha: .14), n.acct),
      'warn' => (warnOf(context).withValues(alpha: .18), mix(warnOf(context), .8, n.tx)),
      'bad' => (n.bad.withValues(alpha: .16), n.bad),
      _ => (n.card2, color ?? n.mut),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[NeoIcon(icon!, size: 13, color: fg), const SizedBox(width: 6)],
        Text(text, maxLines: 1, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: fg, height: 1.35)),
      ]),
    );
  }
}

/// .panel: thẻ --card, viền, bo 14, đệm 20; tiêu đề h2 17px (biểu tượng 18 cách 8).
class WPanel extends StatelessWidget {
  const WPanel({super.key, this.title, this.icon, this.trailing, this.children = const [], this.padding = const EdgeInsets.all(20), this.titleGap = 10, this.background, this.titleWidget});
  final String? title;
  final String? icon;
  final Widget? trailing;
  final Widget? titleWidget;
  final List<Widget> children;
  final EdgeInsets padding;
  final double titleGap;
  final Color? background;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Container(
      padding: padding,
      decoration: BoxDecoration(color: background ?? n.card, border: Border.all(color: n.line), borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        if (title != null || titleWidget != null)
          Padding(
            padding: EdgeInsets.only(bottom: titleGap),
            child: Row(children: [
              if (icon != null) ...[NeoIcon(icon!, size: 18, color: n.tx), const SizedBox(width: 8)],
              Expanded(child: titleWidget ?? Text(title!, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: n.tx, height: 1.3))),
              ?trailing,
            ]),
          ),
        ...children,
      ]),
    );
  }
}

/// .seg: nhóm nút bật một (cao 32, chữ 13/600; nút đang chọn nền --card, có bóng).
class Seg<T> extends StatelessWidget {
  const Seg(this.items, this.value, this.onChanged, {super.key, this.big = false, this.expand = false});
  final List<(T, String, String?)> items; // giá trị, nhãn, biểu tượng
  final T value;
  final ValueChanged<T> onChanged;

  /// .seg cũ (cao 34, chữ 15) như ở thanh lịch.
  final bool big;
  final bool expand;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    Widget b((T, String, String?) it) {
      final on = it.$1 == value;
      return Semantics(
        button: true,
        selected: on,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () => onChanged(it.$1),
            child: Container(
              height: big ? 34 : 32,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? n.card : Colors.transparent,
                borderRadius: BorderRadius.circular(big ? 9 : 8),
                boxShadow: on ? [BoxShadow(color: Colors.black.withValues(alpha: big ? .2 : .15), blurRadius: 3, offset: const Offset(0, 1))] : null,
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (it.$3 != null) ...[NeoIcon(it.$3!, size: 16, color: on ? n.tx : n.mut), const SizedBox(width: 6)],
                Text(it.$2, style: TextStyle(fontSize: big ? 15 : 13, fontWeight: FontWeight.w600, color: on ? n.tx : n.mut)),
              ]),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(big ? 11 : 10)),
      child: Row(mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min, children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 2),
          expand ? Expanded(child: b(items[i])) : b(items[i]),
        ],
      ]),
    );
  }
}

/// nav.att-tabs: thẻ gạch chân đỏ, cao 40, chữ 14/600, đệm 10 24 0, viền dưới.
class AttTabs<T> extends StatelessWidget {
  const AttTabs(this.items, this.value, this.onChanged, {super.key, this.badges = const {}});
  final List<(T, String, String)> items; // giá trị, nhãn, biểu tượng
  final T value;
  final ValueChanged<T> onChanged;
  final Map<T, int> badges;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final phone = isPhone(context);
    return Container(
      width: double.infinity,
      padding: phone ? const EdgeInsets.fromLTRB(10, 6, 10, 0) : const EdgeInsets.fromLTRB(24, 10, 24, 0),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: n.line))),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final it in items) ...[
            if (it != items.first) const SizedBox(width: 4),
            Semantics(
              button: true,
              selected: it.$1 == value,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: () => onChanged(it.$1),
                  splashFactory: NoSplash.splashFactory,
                  hoverColor: Colors.transparent,
                  highlightColor: Colors.transparent,
                  child: Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: it.$1 == value ? n.acc : Colors.transparent, width: 2))),
                    child: Row(children: [
                      NeoIcon(it.$3, size: 16, color: it.$1 == value ? n.tx : n.mut),
                      const SizedBox(width: 7),
                      Text(it.$2, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: it.$1 == value ? n.tx : n.mut)),
                      // .att-tab .unread: web không tô nền, chỉ là số cạnh nhãn
                      if ((badges[it.$1] ?? 0) > 0) ...[const SizedBox(width: 9), Text('${badges[it.$1]}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: it.$1 == value ? n.tx : n.mut))],
                    ]),
                  ),
                ),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}

/// .unread: viên đỏ đếm số.
class Unread extends StatelessWidget {
  const Unread(this.n, {super.key, this.bad = false});
  final int n;
  final bool bad;
  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 18),
    height: 18,
    padding: const EdgeInsets.symmetric(horizontal: 6),
    alignment: Alignment.center,
    decoration: BoxDecoration(color: bad ? context.neo.bad : context.neo.acc, borderRadius: BorderRadius.circular(9)),
    child: Text('$n', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700, height: 1)),
  );
}

/// .att-body: vùng cuộn đệm 20 24 40 (điện thoại 14 12 30).
EdgeInsets attBodyPad(BuildContext c) => isPhone(c) ? const EdgeInsets.fromLTRB(12, 14, 12, 30) : const EdgeInsets.fromLTRB(24, 20, 24, 40);

/// .page: đệm 24 (điện thoại 14 12 30).
EdgeInsets pagePad(BuildContext c) => isPhone(c) ? const EdgeInsets.fromLTRB(12, 14, 12, 30) : const EdgeInsets.all(24);

/// .fl: nhãn 13/700 --mut, cách ô 7px.
class Fl extends StatelessWidget {
  const Fl(this.label, this.child, {super.key, this.trailing});
  final String label;
  final Widget child;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
    Row(children: [
      Flexible(child: Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: context.neo.mut))),
      ?trailing,
    ]),
    const SizedBox(height: 7),
    child,
  ]);
}

/// Ô nhập kiểu .fl>input: cao 42, bo 10, viền --line, nền --bg, chữ 15.
InputDecoration flInput(BuildContext c, {String? hint, Widget? prefix, Widget? suffix, bool dense = false, bool big = false}) {
  final n = c.neo;
  OutlineInputBorder b(Color col) => OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: col));
  return InputDecoration(
    hintText: hint,
    isDense: true,
    filled: true,
    fillColor: n.bg,
    prefixIcon: prefix,
    suffixIcon: suffix,
    hintStyle: TextStyle(color: n.faint, fontSize: big ? 16 : 15),
    // .fl>input cao 42 chữ 15; .field .input (big) cao 44 chữ 16
    contentPadding: EdgeInsets.symmetric(horizontal: big ? 14 : 12, vertical: dense ? 9 : big ? 12 : 11),
    border: b(n.line),
    enabledBorder: b(n.line),
    focusedBorder: b(n.tx.withValues(alpha: .45)),
  );
}

const flText = TextStyle(fontSize: 15, fontWeight: FontWeight.w400);
const fieldText = TextStyle(fontSize: 16, fontWeight: FontWeight.w400);

/// select.input của web: ô chọn viền --line nền --bg, chữ 16 (thanh lịch: cao 38).
class WSelect<T> extends StatelessWidget {
  const WSelect(this.value, this.items, this.onChanged, {super.key, this.height = 44, this.fontSize = 16, this.width});
  final T value;
  final List<(T, String)> items;
  final ValueChanged<T>? onChanged;
  final double height, fontSize;
  final double? width;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Container(
      height: height,
      width: width,
      padding: const EdgeInsets.only(left: 14, right: 8),
      decoration: BoxDecoration(color: n.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: n.line)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: items.any((i) => i.$1 == value) ? value : null,
          isExpanded: width != null,
          isDense: true,
          dropdownColor: n.card,
          borderRadius: BorderRadius.circular(10),
          icon: Padding(padding: const EdgeInsets.only(left: 8), child: NeoIcon('chevD', size: 16, color: n.tx)),
          style: TextStyle(fontSize: fontSize, color: n.tx, fontFamily: 'BeVietnamPro'),
          items: [for (final i in items) DropdownMenuItem(value: i.$1, child: Text(i.$2, overflow: TextOverflow.ellipsis))],
          onChanged: onChanged == null ? null : (v) => v is T ? onChanged!(v) : null,
        ),
      ),
    );
  }
}

/// .field: nhãn 13/700 --mut cách 7, ô .input (cao 44, chữ 16).
class Field extends StatelessWidget {
  const Field(this.label, this.child, {super.key});
  final String label;
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Fl(label, child),
  );
}

/// .sw-row: chữ đậm bên trái, công tắc bên phải.
class SwRow extends StatelessWidget {
  const SwRow(this.title, this.value, this.onChanged, {super.key, this.sub, this.border = true});
  final String title;
  final String? sub;
  final bool value, border;
  final ValueChanged<bool>? onChanged;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return MergeSemantics(
      child: GestureDetector(
        onTap: onChanged == null ? null : () => onChanged!(!value),
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: EdgeInsets.symmetric(vertical: border ? 12 : 6),
          decoration: border ? BoxDecoration(border: Border(bottom: BorderSide(color: n.line))) : null,
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: n.tx)),
                if (sub != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(sub!, style: TextStyle(fontSize: 13, color: n.mut))),
              ]),
            ),
            const SizedBox(width: 16),
            WSwitch(value, onChanged),
          ]),
        ),
      ),
    );
  }
}

/// .switch: 44×26, tắt nền --neut, bật nền --good, nút trắng 20.
class WSwitch extends StatelessWidget {
  const WSwitch(this.value, this.onChanged, {super.key});
  final bool value;
  final ValueChanged<bool>? onChanged;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Semantics(
      toggled: value,
      child: GestureDetector(
        onTap: onChanged == null ? null : () => onChanged!(!value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: 44,
          height: 26,
          padding: const EdgeInsets.all(3),
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          decoration: BoxDecoration(color: value ? n.good : n.neut, borderRadius: BorderRadius.circular(13)),
          child: Container(width: 20, height: 20, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
        ),
      ),
    );
  }
}

/// .tag: nhãn nhỏ 11/700 màu riêng trên nền nhạt 15%.
class WTag extends StatelessWidget {
  const WTag(this.text, this.color, {super.key});
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(color: color.withValues(alpha: .15), borderRadius: BorderRadius.circular(8)),
    child: Text(text, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700)),
  );
}

/// Ô bấm mở lịch chọn ngày / giờ, trông như ô nhập.
class PickBox extends StatelessWidget {
  const PickBox(this.text, this.onTap, {super.key, this.icon = 'calendar', this.big = true});
  final String text;
  final VoidCallback? onTap;
  final String icon;
  final bool big;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: big ? 44 : 42,
        padding: EdgeInsets.symmetric(horizontal: big ? 14 : 12),
        decoration: BoxDecoration(color: n.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: n.line)),
        child: Row(children: [
          Expanded(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: big ? 16 : 15, color: onTap == null ? n.faint : n.tx))),
          NeoIcon(icon, size: 16, color: n.mut),
        ]),
      ),
    );
  }
}

/// Ô chọn kiểu .fl>select: cao 42, viền --line, nền --bg, chữ 15.
class FlSelect<T> extends StatelessWidget {
  const FlSelect(this.value, this.items, this.onChanged, {super.key});
  final T value;
  final List<(T, String)> items;
  final ValueChanged<T?>? onChanged;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Container(
      height: 42,
      padding: const EdgeInsets.only(left: 12, right: 8),
      decoration: BoxDecoration(color: n.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: n.line)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: items.any((i) => i.$1 == value) ? value : null,
          isExpanded: true,
          isDense: true,
          dropdownColor: n.card,
          borderRadius: BorderRadius.circular(10),
          icon: Padding(padding: const EdgeInsets.only(left: 8), child: NeoIcon('chevD', size: 16, color: n.tx)),
          style: flText.copyWith(color: n.tx, fontFamily: 'BeVietnamPro'),
          items: [for (final i in items) DropdownMenuItem(value: i.$1, child: Text(i.$2, overflow: TextOverflow.ellipsis))],
          onChanged: onChanged,
        ),
      ),
    );
  }
}

/// .search: ô tìm có kính lúp (sm cao 36).
class WSearch extends StatelessWidget {
  const WSearch({super.key, this.controller, this.hint, this.onChanged, this.small = true, this.width});
  final TextEditingController? controller;
  final String? hint;
  final ValueChanged<String>? onChanged;
  final bool small;
  final double? width;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Container(
      width: width,
      height: small ? 36 : 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(color: n.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: n.line)),
      child: Row(children: [
        NeoIcon('search', size: 16, color: n.faint),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            controller: controller,
            onChanged: onChanged,
            style: TextStyle(fontSize: 15, color: n.tx),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(color: n.faint, fontSize: 15),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              filled: false,
              isDense: true,
              contentPadding: EdgeInsets.zero,
            ),
          ),
        ),
      ]),
    );
  }
}

/// .modal + .modal-card.wide: nền tối 55%, thẻ rộng tối đa 620 cách đỉnh 12vh; điện thoại: thẻ dưới đáy, rộng hết.
Future<T?> showWebModal<T>(BuildContext context, {required Widget Function(BuildContext) builder, double maxWidth = 620}) => showGeneralDialog<T>(
  context: context,
  barrierDismissible: true,
  barrierLabel: 'Đóng',
  barrierColor: Colors.black.withValues(alpha: .55),
  transitionDuration: const Duration(milliseconds: 150),
  pageBuilder: (c, _, _) => _ModalFrame(maxWidth: maxWidth, child: builder(c)),
);

class _ModalFrame extends StatelessWidget {
  const _ModalFrame({required this.child, required this.maxWidth});
  final Widget child;
  final double maxWidth;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final sz = MediaQuery.sizeOf(context);
    final phone = isPhone(context);
    final kb = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: phone ? EdgeInsets.fromLTRB(8, 8, 8, 8 + kb) : EdgeInsets.fromLTRB(16, sz.height * .12, 16, 16 + kb),
      child: Align(
        alignment: phone ? Alignment.bottomCenter : Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: phone ? double.infinity : maxWidth, maxHeight: sz.height * (phone ? .92 : .84)),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: phone ? const BorderRadius.vertical(top: Radius.circular(18), bottom: Radius.circular(12)) : BorderRadius.circular(16),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .4), blurRadius: 60, offset: const Offset(0, 24))],
            ),
            child: Material(
              color: n.card,
              shape: RoundedRectangleBorder(
                side: BorderSide(color: n.line),
                borderRadius: phone ? const BorderRadius.vertical(top: Radius.circular(18), bottom: Radius.circular(12)) : BorderRadius.circular(16),
              ),
              clipBehavior: Clip.antiAlias,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Phần thân thẻ: hàng tiêu đề (h2 18px + nút x) và nội dung cuộn.
class ModalBody extends StatelessWidget {
  const ModalBody({super.key, required this.title, required this.children, this.icon, this.titleWidget, this.footer});
  final String title;
  final String? icon;
  final Widget? titleWidget;
  final List<Widget> children;
  final Widget? footer;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final pad = isPhone(context) ? 16.0 : 20.0;
    return Padding(
      padding: EdgeInsets.all(pad),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          if (icon != null) ...[NeoIcon(icon!, size: 18, color: n.tx), const SizedBox(width: 8)],
          Expanded(child: titleWidget ?? Text(title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: n.tx))),
          const SizedBox(width: 8),
          Ib('x', tip: 'Đóng', onTap: () => Navigator.of(context).maybePop()),
        ]),
        Flexible(
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: children),
          ),
        ),
        ?footer,
      ]),
    );
  }
}

/// askText của web: hộp nhỏ một ô nhập (hoặc ô nhiều dòng), nút Huỷ + nút đồng ý. Trả null khi đóng.
Future<String?> askText(BuildContext context, {required String title, String? icon, required String label, String value = '', bool area = false, bool danger = false, String ok = 'Lưu', bool allowEmpty = false, String? note, int? max, bool keepExt = false}) =>
    showWebModal<String>(context, builder: (_) => _AskText(title, icon, label, value, area, danger, ok, allowEmpty, note, max, keepExt));

class _AskText extends StatefulWidget {
  const _AskText(this.title, this.icon, this.label, this.value, this.area, this.danger, this.ok, this.allowEmpty, this.note, this.max, this.keepExt);
  final String title, label, value, ok;
  final String? icon, note;
  final bool area, danger, allowEmpty, keepExt;
  final int? max;
  @override
  State<_AskText> createState() => _AskTextState();
}

class _AskTextState extends State<_AskText> {
  late final _c = TextEditingController(text: widget.value);
  @override
  void initState() {
    super.initState();
    final dot = widget.value.lastIndexOf('.');
    _c.selection = TextSelection(baseOffset: 0, extentOffset: widget.keepExt && dot > 0 ? dot : widget.value.length);
  }

  void _done() {
    final v = _c.text.trim();
    if (v.isEmpty && !widget.allowEmpty) return;
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) => ModalBody(
    title: widget.title,
    icon: widget.icon,
    children: [
      const SizedBox(height: 14),
      if (widget.note != null) ...[Text(widget.note!, style: TextStyle(color: context.neo.mut)), const SizedBox(height: 12)],
      Fl(
        widget.label,
        TextField(
          controller: _c,
          autofocus: true,
          minLines: widget.area ? 3 : 1,
          maxLines: widget.area ? 6 : 1,
          maxLength: widget.max ?? (widget.area ? 300 : 180),
          style: flText,
          decoration: flInput(context).copyWith(counterText: ''),
          onSubmitted: widget.area ? null : (_) => _done(),
        ),
      ),
      formActions([
        Btn('Huỷ', onTap: () => Navigator.pop(context)),
        Btn(widget.ok, kind: widget.danger ? BtnKind.danger : BtnKind.primary, onTap: _done),
      ]),
    ],
  );
}

/// Hàng nút cuối form: canh phải, cách 12.
Widget formActions(List<Widget> btns) => Padding(
  padding: const EdgeInsets.only(top: 12),
  child: Wrap(alignment: WrapAlignment.end, spacing: 12, runSpacing: 8, children: btns),
);

/// .empty: chữ --mut giữa vùng, đệm 40.
Widget webEmpty(BuildContext c, String t) => Padding(
  padding: const EdgeInsets.all(40),
  child: Center(child: Text(t, textAlign: TextAlign.center, style: TextStyle(color: c.neo.mut, fontSize: 15))),
);

/// Màu từ "#RRGGBB".
Color? parseHex(String? s) => s != null && RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(s) ? Color(int.parse('FF${s.substring(1)}', radix: 16)) : null;
