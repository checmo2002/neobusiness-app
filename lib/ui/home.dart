import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../store.dart';
import '../theme.dart';
import 'chat.dart';
import '../voice.dart';
import 'admin.dart';
import 'login.dart' show parseLink;
import 'personal.dart';
import 'plan.dart';
import 'platform.dart';
import 'settings.dart';
import 'calendar.dart';
import 'company_settings.dart';
import 'cash.dart';
import 'contracts.dart';
import 'dashboard.dart';
import 'drive.dart';
import 'home_page.dart';
import 'icons.dart';
import 'jobs.dart';
import 'people.dart';
import 'requests.dart';
import 'tasks.dart';
import 'voice.dart';
import 'common.dart';
import 'profile.dart';
import 'scan.dart';
import 'daily_kit.dart' show Btn, BtnKind;
import 'drop.dart' show desktopDrop;

// ---- quy tắc hiện mục, đúng như renderShell() / MORE_VIEWS / attShort() của web
bool _attOn(Store s) => s.features['attendance'] != false;
bool _moneyOn(Store s) => s.features['money'] != false;
bool _isLead(Store s) => s.departments.any((d) => d['id'] == s.me['deptId'] && d['kind'] == 'leadership');
bool _canDash(Store s) => s.me['isAdmin'] == true || _isLead(s);
String _attShort(Store s) => _attOn(s) ? (_isLead(s) ? 'Bảng công' : 'Chấm công') : 'Đơn từ';
String _attIcon(Store s) => _attOn(s) ? 'clock' : 'edit';
String _attLabel(Store s) => !_attOn(s)
    ? 'Đơn từ: gửi và duyệt đơn'
    : _isLead(s)
    ? 'Bảng công và duyệt đơn'
    : 'Chấm công và đơn từ';

/// Các mục ngoài 5 mục chính (MORE_VIEWS): (mục, biểu tượng, tên, mô tả).
List<(String, String, String, String)> moreViews(Store s) {
  final me = s.me, admin = me['isAdmin'] == true;
  return [
    if (me['canContracts'] == true) ('contracts', 'briefcase', 'Hợp đồng', 'Hợp đồng bán hàng, công nợ'),
    if (me['isHr'] == true || admin) ('people', 'users', 'Nhân sự', 'Mời và duyệt người mới, tuyển dụng, hồ sơ, lương'),
    if (_canDash(s) && _moneyOn(s)) ('cash', 'coin', 'Thu chi', 'Sổ thu chi đơn giản: ghi khoản thu, khoản chi'),
    if (_canDash(s)) ('dash', 'chart', 'Dashboard Chủ tịch', _moneyOn(s) ? 'Dòng tiền, doanh số, tiến độ' : 'Doanh số, tiến độ, nhân sự'),
    if (admin) ('admin', 'shield', 'Quản trị công ty', 'Nhân sự, phòng ban, phân quyền'),
    if (admin && s.features['plans'] == true) ('plan', 'plan', 'Gói và xác minh', 'Gói đang dùng, thanh toán, tích xác minh'),
    if (me['isPlatformAdmin'] == true) ('platform', 'globe', 'Quản lý nền tảng', 'Các công ty trên NeoBusiness'),
  ];
}

const _railShort = {'cash': 'Thu chi', 'contracts': 'Hợp đồng', 'people': 'Nhân sự', 'dash': 'Dashboard', 'admin': 'Quản trị', 'plan': 'Gói', 'platform': 'Nền tảng'};
const _railAria = {
  'cash': 'Sổ thu chi',
  'contracts': 'Hợp đồng',
  'people': 'Nhân sự',
  'dash': 'Dashboard Chủ tịch',
  'admin': 'Quản trị công ty',
  'plan': 'Gói và xác minh',
  'platform': 'Quản lý nền tảng',
};

/// Mọi mục người dùng mở được: (mục, tên, biểu tượng web). Thứ tự như thanh trái của web.
List<(String, String, String)> visibleSections(Store s) => [
  ('home', 'Trang chủ', 'home'),
  if (s.features['jobs'] == true) ('jobs', 'Tìm việc', 'briefcase'),
  ('chat', 'Chat', 'chat'),
  ('calendar', 'Lịch', 'calendar'),
  ('tasks', 'Công việc', 'check'),
  ('requests', _attShort(s), _attIcon(s)),
  ('drive', 'Kho file', 'folder'),
  for (final x in moreViews(s)) (x.$1, _railShort[x.$1]!, x.$2),
];

/// Lọc phòng ban trên danh sách kênh (S.deptFilter của web). null = tất cả.
final deptFilter = ValueNotifier<int?>(null);

/// Điện thoại: cột kênh đang mở (trượt từ trái).
final sideOpen = ValueNotifier<bool>(false);
String? _lastChannel; // kênh mở gần nhất: bấm Chat khi đang ở tin nhắn riêng thì quay về kênh này

int _chUnread(Store s) => s.unread.entries.where((e) => e.key.startsWith('c:')).fold(0, (a, e) => a + e.value);
int _dmUnread(Store s) => s.unread.entries.where((e) => e.key.startsWith('d:')).fold(0, (a, e) => a + e.value);
String _cap(int n) => n > 99 ? '99+' : '$n';
Color _hex(String s) => hexColor(s);

/// Trang chủ + tin nhắn riêng ("homeMode" của web): thanh trái sáng nút Trang chủ, cột trái là Tổng quan + tin nhắn riêng.
bool _homeMode(Store s) => s.section == 'home' || s.section == 'dm';

/// Khung chính, giống renderShell() của web. Máy tính: cột biểu tượng | cột kênh | nội dung (| thành viên), thẻ cá nhân nổi ở góc dưới.
/// Điện thoại (≤ 760px): thanh dưới 5 mục + bảng "Thêm"; chat là danh sách kênh, chạm vào thì mở chat toàn màn hình.
/// Bề rộng khung bên (danh sách kênh): người dùng muốn rộng hơn web (260) cho dễ thao tác.
const sideW = 320.0;

class HomeScreen extends StatelessWidget {
  const HomeScreen(this.store, this.voice, {super.key});
  final Store store;
  final Voice voice;

  @override
  Widget build(BuildContext context) {
    void search() => showDialog(context: context, builder: (_) => SearchDialog(store));
    if (store.conv?.startsWith('c:') == true) _lastChannel = store.conv;
    // Ctrl+K (Cmd+K trên Mac) mở tìm tin nhắn ở mọi mục, như web
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyK, control: true): search, const SingleActivator(LogicalKeyboardKey.keyK, meta: true): search},
      child: Focus(autofocus: true, child: LayoutBuilder(builder: (context, c) => c.maxWidth > 760 ? _desktop(context, c) : _phone(context))),
    );
  }

  /// Bấm một mục trên thanh trái / thanh dưới.
  void _go(String sec) {
    if (sec == 'chat' && store.conv?.startsWith('d:') == true && _lastChannel != null) store.open(_lastChannel!);
    store.go(sec);
  }

  Widget _desktop(BuildContext context, BoxConstraints c) {
    final n = context.neo;
    return Scaffold(
      body: ListenableBuilder(
        listenable: voice,
        builder: (context, _) {
          final inVoice = voice.chId != null;
          // Cột kênh chỉ có ở Chat / tin nhắn riêng; mục khác dùng hết bề ngang, thẻ cá nhân thu thành ô nhỏ trong thanh trái
          final side = const {'chat', 'voice', 'dm'}.contains(store.section);
          // --dock: chỗ chừa cho thẻ cá nhân nổi (cửa sổ rất thấp thì bỏ dòng Powered by)
          final low = c.maxHeight <= 600;
          final dock = side ? (inVoice ? 142.0 : (low ? 62.0 : 86.0)) : (inVoice ? 136.0 : 64.0);
          final members = (store.section == 'chat' || store.section == 'dm') && c.maxWidth > 1100;
          return Stack(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SectionRail(store, dockPad: dock, onGo: _go),
                  if (side)
                    Container(
                      width: sideW,
                      padding: EdgeInsets.only(bottom: dock - 8),
                      decoration: BoxDecoration(
                        color: n.side,
                        border: Border(right: BorderSide(color: n.line)),
                      ),
                      child: _side(context, wide: true),
                    ),
                  Expanded(child: OfflineBar(store, child: _content(context, wide: true))),
                  if (members) SizedBox(width: 240, child: store.section == 'dm' ? DmProfilePane(store) : MembersPane(store)),
                ],
              ),
              Positioned(
                left: 8,
                bottom: 8,
                width: side ? 76 + sideW - 16 : 60,
                child: side
                    ? MeDock(store, voice, onOpen: () => _voice(context, voice.chId!, wide: true, join: false), powered: !low)
                    : _MiniDock(store, voice, onOpen: () => _voice(context, voice.chId!, wide: true, join: false)),
              ),
              const Positioned(right: 16, bottom: 16, child: NotifyAsk()),
            ],
          );
        },
      ),
    );
  }

  Widget _phone(BuildContext context) {
    final tab = _homeMode(store)
        ? 'home'
        : const {'chat', 'voice'}.contains(store.section)
        ? 'chat'
        : const {'tasks', 'requests'}.contains(store.section)
        ? store.section
        : 'more';
    final n = context.neo;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, c) => ValueListenableBuilder<bool>(
            valueListenable: sideOpen,
            builder: (context, open, _) {
              final w = (c.maxWidth * .86).clamp(0.0, 330.0);
              return Stack(
                children: [
                  Positioned.fill(child: OfflineBar(store, child: _content(context, wide: false))),
                  // .m-menu: nút mở cột kênh, cố định ở góc trên trái (đầu trang chừa 58px cho nó)
                  Positioned(
                    top: 12,
                    left: 8,
                    child: Hover(
                      onTap: () => sideOpen.value = true,
                      tip: 'Mở danh sách kênh',
                      builder: (_, _) => Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: n.card,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: n.line),
                        ),
                        child: NeoIcon('menu', size: 22, color: n.tx),
                      ),
                    ),
                  ),
                  IgnorePointer(
                    ignoring: !open,
                    child: GestureDetector(
                      onTap: () => sideOpen.value = false,
                      child: AnimatedOpacity(
                        opacity: open ? 1 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: const ColoredBox(color: Color(0x73000000), child: SizedBox.expand()),
                      ),
                    ),
                  ),
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.ease,
                    left: open ? 0 : -w * 1.05,
                    top: 0,
                    bottom: 0,
                    width: w,
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border(right: BorderSide(color: n.line)),
                        boxShadow: open ? const [BoxShadow(color: Color(0x59000000), blurRadius: 50, offset: Offset(20, 0))] : null,
                      ),
                      child: _side(context, wide: false),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
      bottomNavigationBar: _TabBar(
        tab: tab,
        items: [
          ('home', 'home', 'Trang chủ', _dmUnread(store)),
          ('chat', 'chat', 'Chat', _chUnread(store)),
          ('tasks', 'check', 'Công việc', store.badges['tasks'] ?? 0),
          ('requests', _attIcon(store), _attShort(store), store.badges['requests'] ?? 0),
          ('more', 'grid', 'Thêm', 0),
        ],
        onTap: (t) {
          sideOpen.value = false;
          t == 'more' ? _moreSheet(context) : _go(t);
        },
      ),
    );
  }

  Widget _content(BuildContext context, {required bool wide}) {
    switch (store.section) {
      case 'voice' when voice.viewing != null:
        return VoiceStage(store, voice);
      case 'chat' || 'voice' || 'dm':
        // ≤ 1100px không còn cột thành viên: nút ở đầu kênh mở ngăn kéo (như .mem-btn của web)
        return ChatPane(store, onMembers: MediaQuery.sizeOf(context).width <= 1100 ? () => showMembersDrawer(context, store) : null);
      case 'home':
        return HomePage(store, onVoice: (id) => _voice(context, id, wide: wide));
      case 'tasks':
        return TasksPage(store);
      case 'drive':
        return DrivePage(store);
      case 'calendar':
        return CalendarPage(store);
      case 'requests':
        return RequestsPage(store);
      case 'people':
        return PeoplePage(store);
      case 'jobs':
        return JobsPage(store);
      case 'contracts':
        return ContractsPage(store);
      case 'cash':
        return CashPage(store);
      case 'dash':
        return DashboardPage(store);
      case 'admin':
        return AdminPage(store);
      case 'company':
        return CompanySettingsPage(store);
      case 'plan':
        return PlanPage(store);
      case 'platform':
        return PlatformPage(store);
      default:
        return SettingsPage(store);
    }
  }

  /// Bảng "Thêm" trên điện thoại (openMoreSheet() của web).
  Future<void> _moreSheet(BuildContext context) async {
    final s = store;
    final co = s.company;
    final inCo = !_homeMode(s);
    final views = <(String, String, String)>[
      if (s.features['jobs'] == true) ('jobs', 'briefcase', 'Tìm việc, tuyển nhân viên và cộng tác viên (Beta)'),
      ('calendar', 'calendar', 'Lịch và kế hoạch'),
      ('drive', 'folder', 'Kho file'),
      for (final x in moreViews(s)) (x.$1, x.$2, _railAria[x.$1]!),
    ];
    final dark = Theme.of(context).brightness == Brightness.dark;
    final pick = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .82),
      builder: (c) => _MoreSheet(
        store: s,
        rows: [
          _SheetRow.head('Công ty và phòng ban'),
          _SheetRow('#co', Cav(s, co, size: 30, radius: 9), co['name'] as String? ?? '', on: inCo && deptFilter.value == null),
          for (final d in s.departments)
            _SheetRow(
              '#d${d['id']}',
              Dav(s, d, size: 30, radius: 9),
              '${d['name']}${d['visible'] == false ? ' (đã khoá)' : ''}',
              on: inCo && deptFilter.value == d['id'],
              muted: d['visible'] == false,
            ),
          for (final x in s.companies.where((x) => x['id'] != co['id'])) _SheetRow('#c${x['id']}', Cav(s, x, size: 30, radius: 9), 'Chuyển sang ${x['name']}'),
          _SheetRow.sep(),
          for (final v in views) _SheetRow(v.$1, NeoIcon(v.$2, size: 22), v.$3, on: s.section == v.$1),
          _SheetRow('settings', const NeoIcon('gear', size: 22), 'Cài đặt cá nhân', on: s.section == 'settings'),
          _SheetRow('#link', const NeoIcon('link', size: 22), 'Dán link mời hoặc mã QR'),
          _SheetRow.sep(),
          _SheetRow('#theme', NeoIcon(dark ? 'sun' : 'moon', size: 22), dark ? 'Giao diện sáng' : 'Giao diện tối'),
          _SheetRow('#logout', const NeoIcon('logout', size: 22), 'Đăng xuất', danger: true),
        ],
      ),
    );
    if (pick == null || !context.mounted) return;
    if (pick == '#theme') return s.toggleTheme(dark);
    if (pick == '#logout') return s.logout();
    if (pick == '#link') return pasteLink(context, s);
    if (pick == '#co') {
      deptFilter.value = null;
      return _go('chat');
    }
    if (pick.startsWith('#d')) {
      deptFilter.value = int.parse(pick.substring(2));
      return _go('chat');
    }
    if (pick.startsWith('#c')) return s.switchCompany(int.parse(pick.substring(2)));
    _go(pick);
  }

  Widget _side(BuildContext context, {required bool wide}) => ChannelSidebar(
    store,
    voice,
    onOpen: (key) {
      sideOpen.value = false;
      store.open(key);
      final sec = key.startsWith('d:') ? 'dm' : 'chat';
      if (store.section != sec) store.go(sec);
    },
    onVoice: (id, {join = true}) {
      sideOpen.value = false;
      _voice(context, id, wide: wide, join: join);
    },
    wide: wide,
  );

  /// Vào phòng thoại (bấm là vào luôn, như web) rồi mở màn hình phòng: máy tính trong mục, điện thoại một trang riêng.
  void _voice(BuildContext context, Object id, {required bool wide, bool join = true}) {
    if (join && voice.chId != id) {
      voice.join(id);
    } else {
      voice.open(id);
    }
    if (wide) {
      store.go('voice');
    } else {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => Scaffold(body: SafeArea(child: VoiceStage(store, voice, showBack: true))),
        ),
      );
    }
  }
}

/// Rê chuột: dựng lại con với cờ đang rê (thay cho :hover của CSS).
class Hover extends StatefulWidget {
  const Hover({super.key, required this.builder, this.onTap, this.tip, this.cursor = SystemMouseCursors.click});
  final Widget Function(BuildContext context, bool hover) builder;
  final VoidCallback? onTap;
  final String? tip;
  final MouseCursor cursor;
  @override
  State<Hover> createState() => _HoverState();
}

class _HoverState extends State<Hover> {
  bool _h = false;
  @override
  Widget build(BuildContext context) {
    Widget w = MouseRegion(
      cursor: widget.onTap == null ? MouseCursor.defer : widget.cursor,
      onEnter: (_) => setState(() => _h = true),
      onExit: (_) => setState(() => _h = false),
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: widget.onTap, child: widget.builder(context, _h)),
    );
    if (widget.tip != null && widget.tip!.isNotEmpty) w = Tooltip(message: widget.tip!, waitDuration: const Duration(milliseconds: 600), child: w);
    return w;
  }
}

/// Chấm đỏ đếm thông báo `.hb`: nền --bad, chữ trắng 11/700, viền 3px màu cột trái (nhỏ hơn trên nút mục: 16px, viền 2, chữ 10.5).
class _Hb extends StatelessWidget {
  const _Hb(this.n, {this.small = false});
  final int n;
  final bool small;
  @override
  Widget build(BuildContext context) {
    final c = context.neo;
    // box-sizing:content-box: min-width + đệm + viền
    final h = small ? 16.0 : 20.0, b = small ? 2.0 : 3.0, pad = small ? 4.0 : 5.0;
    return Container(
      constraints: BoxConstraints(minWidth: h + 2 * pad + 2 * b, minHeight: h + 2 * b, maxHeight: h + 2 * b),
      padding: EdgeInsets.symmetric(horizontal: pad + b),
      decoration: BoxDecoration(
        color: c.bad,
        borderRadius: BorderRadius.circular(h),
        border: Border.all(color: c.rail, width: b),
      ),
      child: Center(
        widthFactor: 1,
        child: Text(
          _cap(n),
          style: TextStyle(color: Colors.white, fontSize: small ? 10.5 : 11, fontWeight: FontWeight.w700, height: 1),
        ),
      ),
    );
  }
}

/// Cột biểu tượng bên trái, giống `.rail` của web v1.4.8+: Trang chủ, Tìm việc, công ty, Chat, Lịch, Công việc, Chấm công, Kho file, mục thêm.
class SectionRail extends StatelessWidget {
  const SectionRail(this.store, {super.key, required this.dockPad, required this.onGo});
  final Store store;
  final double dockPad;
  final void Function(String) onGo;

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final s = store;
    final mv = moreViews(s);
    return LayoutBuilder(
      builder: (context, c) {
        final h = c.maxHeight;
        final compact = h <= 760, tiny = h <= 720; // @media (max-height:760px / 720px)
        final gap = compact ? 2.0 : 6.0;
        final padTop = compact ? 8.0 : 12.0;
        // fitRail(): đủ chỗ thì hiện thẳng mọi mục kèm chữ; thiếu thì bỏ chữ; vẫn thiếu thì gom vào "Thêm"
        final labelled = tiny
            ? 40.0
            : compact
            ? 44.0
            : 50.0;
        final cos = (s.companies.length * 60.0 + 48 + 8.0 * s.companies.length + 6).clamp(0.0, h * .32);
        final jobs = s.features['jobs'] == true;
        double used(int extras, double btn) => padTop + dockPad + 48 + (compact ? 0 : 17 + gap) + (jobs ? 58 + gap : 0) + 10 + gap + cos + gap + 10 + gap + 5 * (labelled + gap) + extras * (btn + gap);
        var mode = 'more'; // more | full | nolab
        if (mv.length > 1) {
          if (used(mv.length, labelled) <= h) {
            mode = 'full';
          } else if (!tiny && used(mv.length, 44) <= h) {
            mode = 'nolab';
          }
        }
        final labels = !tiny && mode != 'nolab';
        final cur = s.section == 'voice' ? 'chat' : s.section;
        final btnH = tiny ? 40.0 : (mode == 'nolab' ? 44.0 : null);
        Widget nav(String sec, String icon, String label, String tip, {int badge = 0, bool beta = false}) =>
            _RailBtn(icon: icon, label: labels ? label : null, tip: tip, on: cur == sec, badge: badge, beta: beta, compact: compact, height: btnH, onTap: () => onGo(sec));
        final bg = s.badges;
        return Container(
          width: 76,
          decoration: BoxDecoration(
            color: n.rail,
            border: Border(right: BorderSide(color: n.line)),
          ),
          padding: EdgeInsets.only(top: padTop, bottom: dockPad),
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
            child: SingleChildScrollView(
              child: Column(
                children: [
                  _HomeBtn(store: s, on: _homeMode(s), onTap: () => onGo('home')),
                  if (!compact) ...[
                    SizedBox(height: gap + 3),
                    Text(
                      'Trang chủ',
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, height: 1.15, letterSpacing: .1, color: n.mut),
                    ),
                    const SizedBox(height: 2),
                  ],
                  if (jobs) ...[SizedBox(height: gap), nav('jobs', 'briefcase', 'Tìm việc', 'Tìm việc / Tuyển NV, CTV (Beta)', beta: true)],
                  SizedBox(height: gap),
                  const _RailSep(),
                  SizedBox(height: gap),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: h * .32),
                    child: _Companies(store: s, sel: !_homeMode(s) && deptFilter.value == null),
                  ),
                  SizedBox(height: gap),
                  const _RailSep(),
                  SizedBox(height: gap),
                  nav('chat', 'chat', 'Chat', 'Chat', badge: _chUnread(s)),
                  SizedBox(height: gap),
                  nav('calendar', 'calendar', 'Lịch', 'Lịch và kế hoạch', badge: bg['calendar'] ?? 0),
                  SizedBox(height: gap),
                  nav('tasks', 'check', 'Công việc', 'Công việc và điểm đóng góp', badge: bg['tasks'] ?? 0),
                  SizedBox(height: gap),
                  nav('requests', _attIcon(s), _attShort(s), _attLabel(s), badge: bg['requests'] ?? 0),
                  SizedBox(height: gap),
                  nav('drive', 'folder', 'Kho file', 'Kho file'),
                  if (mv.length == 1) ...[SizedBox(height: gap), nav(mv.first.$1, mv.first.$2, _railShort[mv.first.$1]!, mv.first.$3, badge: mv.first.$1 == 'people' ? _hr(s) : 0)],
                  if (mv.length > 1 && mode != 'more')
                    for (final x in mv) ...[SizedBox(height: gap), nav(x.$1, x.$2, _railShort[x.$1]!, x.$3, badge: x.$1 == 'people' ? _hr(s) : 0)],
                  if (mv.length > 1 && mode == 'more') ...[
                    SizedBox(height: gap),
                    ValueListenableBuilder<bool>(
                      valueListenable: _moreOpen,
                      builder: (bc, open, _) => _RailBtn(
                        icon: 'grid',
                        label: labels ? 'Thêm' : null,
                        tip: 'Hợp đồng và quản lý',
                        on: mv.any((x) => x.$1 == cur),
                        badge: _hr(s),
                        compact: compact,
                        height: btnH,
                        open: open,
                        onTap: () => _openRailMore(bc, s, mv, onGo),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  static int _hr(Store s) => (s.boot['hrPending'] ?? 0) as int;
}

final _moreOpen = ValueNotifier<bool>(false);

/// Bảng "Thêm" nổi cạnh nút (openRailMore() của web): mỗi dòng có biểu tượng, tên, mô tả; nhóm "Quản lý".
Future<void> _openRailMore(BuildContext btn, Store s, List<(String, String, String, String)> items, void Function(String) onGo) async {
  final box = btn.findRenderObject() as RenderBox;
  final r = box.localToGlobal(Offset.zero) & box.size;
  final firstMgmt = items.indexWhere((x) => x.$1 != 'contracts');
  _moreOpen.value = true;
  final pick = await showDialog<String>(
    context: btn,
    barrierColor: Colors.transparent,
    builder: (c) {
      final n = c.neo;
      return CustomSingleChildLayout(
        delegate: _NextTo(r),
        child: SizedBox(
          width: 268,
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: n.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: n.line),
              boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 44, offset: Offset(0, 18))],
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, x) in items.indexed) ...[
                    if (i == firstMgmt && firstMgmt > 0)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
                        child: Text(
                          'QUẢN LÝ',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: .66, color: n.faint),
                        ),
                      ),
                    Hover(
                      onTap: () => Navigator.pop(c, x.$1),
                      builder: (_, h) => Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: s.section == x.$1
                              ? n.accSoft(.16)
                              : h
                              ? n.card2
                              : null,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(10)),
                              child: NeoIcon(x.$2, size: 18, color: n.acct),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    x.$3,
                                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: n.tx),
                                  ),
                                  Text(x.$4, style: TextStyle(fontSize: 12, color: n.mut)),
                                ],
                              ),
                            ),
                            if (x.$1 == 'people' && SectionRail._hr(s) > 0) _Pill(SectionRail._hr(s), color: n.acc),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
  _moreOpen.value = false;
  if (pick != null) onGo(pick);
}

/// Đặt bảng nổi bên phải nút, mép trên ngang nút nhưng không tràn khỏi màn hình (như openRailMore() của web).
class _NextTo extends SingleChildLayoutDelegate {
  _NextTo(this.r);
  final Rect r;
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) => c.loosen();
  @override
  Offset getPositionForChild(Size size, Size child) => Offset(r.right + 8, r.top.clamp(8.0, (size.height - child.height - 8).clamp(8.0, double.infinity)));
  @override
  bool shouldRelayout(_NextTo old) => old.r != r;
}

class _RailSep extends StatelessWidget {
  const _RailSep();
  @override
  Widget build(BuildContext context) => Container(
    width: 28,
    height: 2,
    margin: const EdgeInsets.symmetric(vertical: 4),
    decoration: BoxDecoration(color: context.neo.line, borderRadius: BorderRadius.circular(1)),
  );
}

/// `.home-btn`: 48×48 bo 16, nền --card2 dấu NeoBusiness màu --acct; đang mở / rê chuột: bo 13, nền --acc dấu trắng, vạch trắng bên trái.
class _HomeBtn extends StatelessWidget {
  const _HomeBtn({required this.store, required this.on, required this.onTap});
  final Store store;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final dm = _dmUnread(store);
    return Hover(
      onTap: onTap,
      tip: 'Trang chủ và tin nhắn riêng',
      builder: (_, h) {
        final hot = on || h;
        return SizedBox(
          width: 75,
          height: 48,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              if (on) Positioned(left: 1.5, top: 10, child: _Indicator(n.tx, 28)),
              Positioned(
                left: 13.5,
                top: h && !on ? -1 : 0,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: hot ? n.acc : n.card2, borderRadius: BorderRadius.circular(hot ? 13 : 16)),
                  child: NeoMark(size: 24, color: hot ? Colors.white : n.acct),
                ),
              ),
              if (dm > 0) Positioned(right: 13.5 - 6, top: -5, child: _Hb(dm)),
            ],
          ),
        );
      },
    );
  }
}

class _Indicator extends StatelessWidget {
  const _Indicator(this.color, this.h);
  final Color color;
  final double h;
  @override
  Widget build(BuildContext context) => Container(
    width: 4,
    height: h,
    decoration: BoxDecoration(
      color: color,
      borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)),
    ),
  );
}

/// Nút mục trên cột trái: 66 ngang, biểu tượng 22 + chữ 10.5/600; đang mở nền đỏ 18% chữ --acct; rê chuột nền --card2.
class _RailBtn extends StatelessWidget {
  const _RailBtn({
    required this.icon,
    required this.label,
    required this.tip,
    required this.on,
    required this.onTap,
    this.badge = 0,
    this.beta = false,
    this.compact = false,
    this.height,
    this.open = false,
  });
  final String icon, tip;
  final String? label;
  final bool on, beta, compact, open;
  final double? height; // cửa sổ thấp: 40 (không chữ) / 44 (.nolab)
  final int badge;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Hover(
      onTap: onTap,
      tip: tip,
      builder: (_, hov) {
        final h = hov || open; // "Thêm" đang mở: giữ màu như rê chuột
        final fg = on
            ? n.acct
            : h
            ? n.tx
            : n.mut;
        final minH = label == null || compact ? 44.0 : 50.0;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 66,
              height: height,
              constraints: height == null ? BoxConstraints(minHeight: minH) : null,
              padding: compact ? const EdgeInsets.fromLTRB(2, 4, 2, 4) : const EdgeInsets.fromLTRB(2, 6, 2, 5),
              decoration: BoxDecoration(
                color: on
                    ? n.accSoft()
                    : h
                    ? n.card2
                    : null,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  NeoIcon(icon, size: 22, color: fg),
                  if (label != null) ...[
                    SizedBox(height: compact ? 2 : 3),
                    Text(
                      label!,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.visible,
                      style: TextStyle(fontSize: compact ? 10 : 10.5, fontWeight: FontWeight.w600, height: 1.15, letterSpacing: .1, color: fg),
                    ),
                  ],
                  if (beta) ...[
                    const SizedBox(height: 1),
                    Text(
                      'BETA',
                      style: TextStyle(fontSize: 8, fontWeight: FontWeight.w800, letterSpacing: .64, height: 1, color: n.warn),
                    ),
                  ],
                ],
              ),
            ),
            if (badge > 0) Positioned(right: 8, top: 2, child: _Hb(badge, small: true)),
          ],
        );
      },
    );
  }
}

/// Danh sách công ty (#cos): công ty đang dùng nằm trong khung nhạt (.co-group), viền đỏ; nút "+" viền nét đứt.
class _Companies extends StatelessWidget {
  const _Companies({required this.store, required this.sel});
  final Store store;
  final bool sel;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final s = store;
    Widget co(Map c) {
      final cur = c['id'] == s.company['id'];
      return Hover(
        onTap: cur ? () => s.go('chat') : () => s.switchCompany(c['id'] as int),
        tip: '${c['name']}${c['badgeName'] != null ? ' · ${c['badgeName']}' : ''}',
        builder: (_, h) => SizedBox(
          width: 48,
          height: 48,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              if (cur && sel) Positioned(left: -12 + 2, top: 12 - 2, child: _Indicator(n.tx, 24)),
              Container(
                width: 48,
                height: 48,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: cur ? n.acc : Colors.transparent, width: 2),
                ),
                child: Cav(s, c, size: 40, radius: h ? 11 : 14),
              ),
              if (c['badge'] != null)
                Positioned(
                  right: -6,
                  bottom: -6,
                  child: Container(
                    padding: const EdgeInsets.all(1),
                    decoration: BoxDecoration(color: n.rail, shape: BoxShape.circle),
                    child: VerifiedBadge(c, size: 16),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.only(top: 2, bottom: 4),
      child: Column(
        children: [
          for (final c in s.companies) ...[
            if (c['id'] == s.company['id'])
              Container(
                width: 58,
                padding: const EdgeInsets.only(top: 4, bottom: 8),
                decoration: BoxDecoration(color: Neo.mix(n.acc, .09, n.card), borderRadius: BorderRadius.circular(18)),
                child: Center(child: co(c)),
              )
            else
              co(c),
            const SizedBox(height: 8),
          ],
          Hover(
            onTap: () => pasteLink(context, s),
            tip: 'Tham gia hoặc tạo công ty',
            builder: (_, h) => CustomPaint(
              painter: _Dashed(h ? n.acc : n.line, 16),
              child: SizedBox(
                width: 48,
                height: 48,
                child: Center(child: NeoIcon('plus', size: 20, color: h ? n.acct : n.mut)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Viền nét đứt 2px (border:2px dashed của CSS).
class _Dashed extends CustomPainter {
  _Dashed(this.color, this.radius);
  final Color color;
  final double radius;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)).deflate(1));
    for (final m in path.computeMetrics()) {
      for (double d = 0; d < m.length; d += 10) {
        canvas.drawPath(m.extractPath(d, d + 6), p);
      }
    }
  }

  @override
  bool shouldRepaint(_Dashed old) => old.color != color;
}

/// Thanh dưới 5 mục trên điện thoại (#tabbar của web): cao 56, biểu tượng 24, chữ 11/500, đang mở màu --acct.
class _TabBar extends StatelessWidget {
  const _TabBar({required this.tab, required this.items, required this.onTap});
  final String tab;
  final List<(String, String, String, int)> items;
  final void Function(String) onTap;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final pad = MediaQuery.paddingOf(context).bottom;
    return Container(
      height: 56 + pad,
      padding: EdgeInsets.fromLTRB(4, 0, 4, pad),
      decoration: BoxDecoration(
        color: n.rail,
        border: Border(top: BorderSide(color: n.line)),
      ),
      child: Row(
        children: [
          for (final x in items)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onTap(x.$1),
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        NeoIcon(x.$2, size: 24, color: tab == x.$1 ? n.acct : n.mut),
                        const SizedBox(height: 3),
                        Text(
                          x.$3,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: tab == x.$1 ? n.acct : n.mut),
                        ),
                      ],
                    ),
                    // .tb-badge: trên cách 5, mép trái ở giữa + 6px; vòng 2px màu thanh (box-shadow, không chiếm chỗ)
                    if (x.$4 > 0)
                      Positioned.fill(
                        child: LayoutBuilder(
                          builder: (_, c) => Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Positioned(
                                top: 5 - 2,
                                left: c.maxWidth / 2 + 6 - 2,
                                child: Container(
                                  constraints: const BoxConstraints(minWidth: 21),
                                  height: 21,
                                  padding: const EdgeInsets.symmetric(horizontal: 7),
                                  decoration: BoxDecoration(
                                    color: n.bad,
                                    borderRadius: BorderRadius.circular(11),
                                    border: Border.all(color: n.rail, width: 2),
                                  ),
                                  child: Center(
                                    widthFactor: 1,
                                    child: Text(
                                      _cap(x.$4),
                                      style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700, height: 1),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SheetRow {
  const _SheetRow(this.key, this.icon, this.label, {this.on = false, this.muted = false, this.danger = false}) : kind = 0;
  const _SheetRow.head(this.label) : key = '', icon = null, on = false, muted = false, danger = false, kind = 1;
  const _SheetRow.sep() : key = '', icon = null, label = '', on = false, muted = false, danger = false, kind = 2;
  final String key, label;
  final Widget? icon;
  final bool on, muted, danger;
  final int kind;
}

/// Bảng "Thêm" (#msheet): tay nắm, "Công ty và phòng ban", các mục, giao diện, đăng xuất.
class _MoreSheet extends StatelessWidget {
  const _MoreSheet({required this.store, required this.rows});
  final Store store;
  final List<_SheetRow> rows;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(top: 6, bottom: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 5,
                margin: const EdgeInsets.only(top: 6, bottom: 8),
                decoration: BoxDecoration(color: n.line, borderRadius: BorderRadius.circular(3)),
              ),
            ),
            for (final r in rows)
              switch (r.kind) {
                1 => Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
                  child: Text(
                    r.label,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: n.mut),
                  ),
                ),
                2 => Container(height: 1, color: n.line, margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 6)),
                _ => InkWell(
                  onTap: () => Navigator.pop(context, r.key),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 52),
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 32,
                          height: 32,
                          child: Center(
                            child: IconTheme(
                              data: IconThemeData(color: n.mut),
                              child: r.icon!,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            r.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: r.on ? FontWeight.w700 : FontWeight.w400,
                              color: r.danger
                                  ? n.bad
                                  : r.muted
                                  ? n.mut
                                  : n.tx,
                            ),
                          ),
                        ),
                        if (r.on) NeoIcon('check', size: 20, color: n.acct),
                      ],
                    ),
                  ),
                ),
              },
          ],
        ),
      ),
    );
  }
}

/// Cột kênh (`.side` của web). Trang chủ / tin nhắn riêng: "Tổng quan" + tin nhắn riêng. Mục khác: đầu cột công ty,
/// chọn phòng ban, kênh theo phòng ban, nhóm riêng tư. Điện thoại: kèm thẻ cá nhân ở cuối (không nổi).
class ChannelSidebar extends StatelessWidget {
  const ChannelSidebar(this.store, this.voice, {super.key, required this.onOpen, required this.onVoice, this.wide = true});
  final Store store;
  final Voice voice;
  final void Function(String key) onOpen;
  final void Function(Object id, {bool join}) onVoice;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final home = _homeMode(store);
    return ValueListenableBuilder<int?>(
      valueListenable: deptFilter,
      builder: (context, filter, _) {
        if (filter != null && !store.departments.any((d) => d['id'] == filter)) filter = null;
        final body = home ? _dmList(context) : _channels(context, filter);
        return Container(
          color: n.side,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                decoration: BoxDecoration(
                  border: Border(bottom: BorderSide(color: n.line)),
                ),
                child: home ? _homeHead(context) : _head(context, filter),
              ),
              Expanded(
                child: ListView(padding: const EdgeInsets.all(8), children: body),
              ),
              if (!wide)
                ListenableBuilder(
                  listenable: voice,
                  builder: (_, _) => MeDock(store, voice, onOpen: () => onVoice(voice.chId!, join: false), floating: false),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _row(BuildContext context, List<Widget> kids) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
    child: Row(children: kids),
  );

  Widget _titles(BuildContext context, Widget t, String sub) {
    final n = context.neo;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          DefaultTextStyle.merge(
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: n.tx),
            child: t,
          ),
          const SizedBox(height: 2),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: n.mut),
          ),
        ],
      ),
    );
  }

  Widget _homeHead(BuildContext context) =>
      _row(context, [_titles(context, const Text('Trang chủ'), 'Tổng quan và tin nhắn riêng'), const SizedBox(width: 10), Ib('plus', tip: 'Tin nhắn mới', iconSize: 20, onTap: () => _newDm(context))]);

  Widget _head(BuildContext context, int? filter) {
    final s = store;
    final c = s.company;
    final kids = <Widget>[];
    if (filter != null) {
      final d = s.departments.firstWhere((x) => x['id'] == filter);
      final count = s.users.values.where((u) => u.deptId == d['id']).length;
      kids.add(
        _row(context, [
          Dav(s, d, size: 36),
          const SizedBox(width: 10),
          _titles(context, Text('${d['name']}', maxLines: 1, overflow: TextOverflow.ellipsis), '${d['kind'] == 'leadership' ? 'Ban lãnh đạo' : 'Phòng ban'} · $count người'),
          if (d['canManage'] == true) Ib('gear', tip: 'Sửa giao diện phòng ban', onTap: () => s.go('company')),
        ]),
      );
    } else {
      final dept = s.departments.where((d) => d['id'] == s.me['deptId']).firstOrNull?['name'] ?? '';
      if (c['banner'] != null) {
        kids.add(
          Container(
            height: MediaQuery.sizeOf(context).height <= 760 ? 60 : 88,
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: context.neo.line)),
            ),
            child: Image.network(s.api.abs(c['banner'] as String), headers: s.api.authHeaders, fit: BoxFit.cover, width: double.infinity),
          ),
        );
      }
      kids.add(
        _row(context, [
          _titles(
            context,
            Row(
              children: [
                Flexible(child: Text('${c['name'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis)),
                if (c['badge'] != null) ...[const SizedBox(width: 6), VerifiedBadge(c, size: 17)],
              ],
            ),
            '${c['planName'] ?? ''} · $dept',
          ),
          if (s.me['isAdmin'] == true || s.departments.any((d) => d['canManage'] == true)) ...[const SizedBox(width: 10), Ib('gear', tip: 'Cài đặt công ty', onTap: () => s.go('company'))],
        ]),
      );
    }
    if (s.departments.length >= 2) {
      kids.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: _DeptSelect(store: s, filter: filter),
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: kids);
  }

  Widget _sect(BuildContext context, String t, {List<Widget> acts = const []}) {
    final n = context.neo;
    return Padding(
      padding: EdgeInsets.fromLTRB(8, 12, acts.isEmpty ? 8 : 4, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              t.toUpperCase(),
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: .66, color: n.faint),
            ),
          ),
          ...acts,
        ],
      ),
    );
  }

  /// renderDmList(): Tổng quan, tiêu đề Tin nhắn riêng có dấu +, từng cuộc trò chuyện (ảnh 34, tên + chức vụ, tin cuối).
  List<Widget> _dmList(BuildContext context) {
    final n = context.neo;
    final s = store;
    return [
      _Dmi(
        on: s.section == 'home',
        onTap: () {
          sideOpen.value = false;
          s.go('home');
        },
        lead: (on) => Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(shape: BoxShape.circle, color: on ? n.acc : n.card2),
          child: NeoIcon('home', size: 18, color: on ? Colors.white : n.mut),
        ),
        title: const Text('Tổng quan'),
      ),
      _sect(
        context,
        'Tin nhắn riêng',
        acts: [Ib('plus', tip: 'Tin nhắn mới', size: 24, iconSize: 16, color: n.faint, onTap: () => _newDm(context))],
      ),
      if (s.dms.isEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
          child: Text('Chưa có cuộc trò chuyện nào. Bấm dấu + hoặc bấm tên một đồng nghiệp để nhắn riêng.', style: TextStyle(color: n.faint, fontSize: 13, height: 1.5)),
        ),
      for (final t in s.dms)
        Builder(
          builder: (context) {
            final key = 'd:${t.id}';
            final un = s.unread[key] ?? 0;
            final last = t.j['last'] as Map?;
            final u = s.users[t.otherId];
            return _Dmi(
              on: s.section == 'dm' && s.conv == key,
              unread: un > 0,
              onTap: () => onOpen(key),
              lead: (_) => Avatar(s, s.userById(t.otherId), size: 34, online: s.online.contains(t.otherId)),
              title: Row(
                children: [
                  Flexible(child: Text('${t.other['name'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis)),
                  if (u != null && roleStyles[u.position] != null) ...[const SizedBox(width: 4), RoleIcon(u.position, size: 13)],
                ],
              ),
              sub: last == null ? 'Chưa có tin nhắn' : '${last['userId'] == s.myId ? 'Bạn: ' : ''}${'${last['body'] ?? ''}'.characters.take(60)}',
              trail: [
                if (voice.rosterOf('dm:${t.id}').isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: NeoIcon('phone', size: 14, color: n.good),
                  ),
                if (un > 0)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: _Pill(un, color: n.bad),
                  ),
              ],
            );
          },
        ),
    ];
  }

  /// renderChannels(): kênh theo phòng ban (kênh thoại xuống cuối nhóm), rồi nhóm riêng tư. Phòng ban bị khoá: ghi chú + thành viên.
  List<Widget> _channels(BuildContext context, int? filter) {
    final n = context.neo;
    final s = store;
    if (filter != null) {
      final d = s.departments.firstWhere((x) => x['id'] == filter);
      if (d['visible'] == false) {
        final people = s.users.values.where((u) => u.deptId == d['id']).toList();
        return [
          Container(
            margin: const EdgeInsets.all(8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(10)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NeoIcon('lock', size: 18, color: n.mut),
                const SizedBox(width: 10),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(text: 'Kênh của '),
                        TextSpan(
                          text: '${d['name']}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        TextSpan(text: ' chỉ dành cho thành viên phòng${d['kind'] == 'leadership' ? '' : ' và Ban lãnh đạo'}.'),
                      ],
                    ),
                    style: TextStyle(fontSize: 13, color: n.mut, height: 1.45),
                  ),
                ),
              ],
            ),
          ),
          _sect(context, 'Thành viên — ${people.length}'),
          for (final u in people)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              child: Row(
                children: [
                  Avatar(s, u, size: 26, online: s.online.contains(u.id)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(u.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
                  ),
                  Text(positions[u.position] ?? '', style: TextStyle(fontSize: 12, color: n.faint)),
                ],
              ),
            ),
        ];
      }
    }
    final groups = filter != null
        ? [s.departments.firstWhere((x) => x['id'] == filter)]
        : [
            <String, dynamic>{'id': null, 'name': 'Toàn công ty'},
            ...s.departments,
          ];
    return [
      for (final g in groups)
        if (s.channels.any((c) => c.deptId == g['id'] && c.teamId == null)) ...[
          _sect(context, '${g['name']}'),
          for (final ch in [...s.channels.where((c) => c.deptId == g['id'] && c.teamId == null && !c.isVoice), ...s.channels.where((c) => c.deptId == g['id'] && c.teamId == null && c.isVoice)])
            _chan(context, ch),
        ],
      if (filter == null) ..._teams(context),
    ];
  }

  Widget _chan(BuildContext context, Channel ch) {
    if (ch.isVoice) {
      return ListenableBuilder(
        listenable: voice,
        builder: (_, _) => VoiceChannelTile(store, voice, ch, onOpen: () => onVoice(ch.id)),
      );
    }
    final key = 'c:${ch.id}';
    return _Ch(icon: ch.j['ai'] == true ? 'sparkle' : 'hash', label: ch.name, on: store.section == 'chat' && store.conv == key, unread: store.unread[key] ?? 0, onTap: () => onOpen(key));
  }

  /// teamsSection(): đầu mục có khiên (truy cập khẩn cấp) và +, mỗi nhóm một tiêu đề có biểu tượng màu và bánh răng.
  List<Widget> _teams(BuildContext context) {
    final n = context.neo;
    final ts = teamsOf(store);
    return [
      _sect(
        context,
        'Nhóm riêng tư',
        acts: [
          if (canEmergencyOf(store)) Ib('shield', tip: 'Tất cả nhóm trong công ty', size: 24, iconSize: 14, color: n.faint, onTap: () => showAllTeamsDialog(context, store)),
          Ib('plus', tip: 'Tạo nhóm riêng', size: 24, iconSize: 14, color: n.faint, onTap: () => showTeamDialog(context, store)),
        ],
      ),
      if (ts.isEmpty)
        Hover(
          onTap: () => showTeamDialog(context, store),
          builder: (_, h) => Padding(
            padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
            child: CustomPaint(
              painter: _Dashed(h ? n.acc : n.line, 10),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    NeoIcon('lock', size: 16, color: h ? n.tx : n.mut),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('Tạo nhóm cho dự án. Chỉ người được mời mới thấy, kể cả Ban lãnh đạo.', style: TextStyle(color: h ? n.tx : n.mut, fontSize: 12, height: 1.45)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      for (final t in ts)
        Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Hover(
                builder: (_, h) => Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 6, 4),
                  child: Row(
                    children: [
                      _TeamIc(t, size: 16),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${t['name'] ?? ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: t['readOnly'] == true ? n.mut : n.tx),
                        ),
                      ),
                      if (t['readOnly'] == true)
                        Tooltip(
                          message: 'Bạn đang xem bằng truy cập khẩn cấp',
                          child: Container(
                            margin: const EdgeInsets.only(left: 8),
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                            decoration: BoxDecoration(color: n.bad.withValues(alpha: .18), borderRadius: BorderRadius.circular(6)),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                NeoIcon('eye', size: 12, color: n.bad),
                                const SizedBox(width: 3),
                                Text(
                                  'KHẨN CẤP',
                                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: n.bad),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if ((t['watchers'] as List?)?.isNotEmpty == true)
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Tooltip(
                            message: 'Có người đang xem bằng truy cập khẩn cấp',
                            child: NeoIcon('alert', size: 14, color: n.warn),
                          ),
                        ),
                      const SizedBox(width: 8),
                      Opacity(
                        opacity: h ? 1 : 0,
                        child: Ib(
                          'gear',
                          tip: 'Cài đặt nhóm',
                          size: 24,
                          iconSize: 14,
                          color: n.faint,
                          onTap: () => showTeamDialog(context, store, teamId: t['id'] as int),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              for (final ch in [...store.channels.where((c) => c.teamId == t['id'] && !c.isVoice), ...store.channels.where((c) => c.teamId == t['id'] && c.isVoice)])
                Padding(padding: const EdgeInsets.only(left: 12), child: _chan(context, ch)),
            ],
          ),
        ),
    ];
  }

  Future<void> _newDm(BuildContext context) async {
    final pick = await showDialog<int>(context: context, builder: (_) => PeoplePicker(store));
    if (pick != null) {
      await store.openDmWith(pick);
      final key = store.conv;
      if (key != null) onOpen(key);
    }
  }
}

/// `.team-ic`: ô vuông bo 30%, nền chuyển màu nhóm, biểu tượng trắng.
class _TeamIc extends StatelessWidget {
  const _TeamIc(this.t, {this.size = 18});
  final Map t;
  final double size;
  @override
  Widget build(BuildContext context) {
    final c = _hex('${t['color'] ?? '#7C5CFF'}');
    return Container(
      width: size + 8,
      height: size + 8,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular((size + 8) * .3),
        gradient: LinearGradient(begin: const Alignment(-.6, -1), end: const Alignment(.6, 1), colors: [Neo.mix(c, .8, Colors.white), c]),
        boxShadow: [BoxShadow(color: c.withValues(alpha: .4), blurRadius: 8, offset: const Offset(0, 2))],
      ),
      child: NeoIcon('${t['icon'] ?? 'users'}', size: size - 2, color: Colors.white),
    );
  }
}

/// Số chưa đọc `.unread`: cao 18, bo 9, chữ trắng 11/700.
class _Pill extends StatelessWidget {
  const _Pill(this.n, {required this.color});
  final int n;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 18),
    height: 18,
    padding: const EdgeInsets.symmetric(horizontal: 6),
    alignment: Alignment.center,
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(9)),
    child: Text(
      _cap(n),
      style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700, height: 1),
    ),
  );
}

/// Một kênh `.ch`: # + tên 14/500 màu --faint; rê chuột / đang mở nền --card2 chữ --tx; chưa đọc: vạch trắng bên trái + số.
class _Ch extends StatelessWidget {
  const _Ch({required this.icon, required this.label, required this.on, required this.unread, required this.onTap});
  final String icon, label;
  final bool on;
  final int unread;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Hover(
      onTap: onTap,
      builder: (_, h) {
        final fg = on || h ? n.tx : n.faint;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
              decoration: BoxDecoration(color: on || h ? n.card2 : null, borderRadius: BorderRadius.circular(8)),
              child: Row(
                children: [
                  NeoIcon(icon, size: 17, color: fg),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: unread > 0
                            ? FontWeight.w700
                            : on
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: unread > 0 ? n.tx : fg,
                      ),
                    ),
                  ),
                  if (unread > 0) _Pill(unread, color: n.acc),
                ],
              ),
            ),
            if (unread > 0) Positioned(left: -8, top: 0, bottom: 0, child: Center(child: _Indicator(n.tx, 8))),
          ],
        );
      },
    );
  }
}

/// Một dòng tin nhắn riêng `.dmi`: ảnh 34, tên 14/600, dòng nhỏ 12; đang mở nền --card2.
class _Dmi extends StatelessWidget {
  const _Dmi({required this.on, required this.onTap, required this.lead, required this.title, this.sub, this.unread = false, this.trail = const []});
  final bool on, unread;
  final VoidCallback onTap;
  final Widget Function(bool on) lead;
  final Widget title;
  final String? sub;
  final List<Widget> trail;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Hover(
      onTap: onTap,
      builder: (_, h) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(color: on || h ? n.card2 : null, borderRadius: BorderRadius.circular(9)),
        child: Row(
          children: [
            lead(on),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DefaultTextStyle.merge(
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: n.tx),
                    child: title,
                  ),
                  if (sub != null)
                    Text(
                      sub!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: unread
                            ? n.tx
                            : on
                            ? n.tx
                            : n.mut,
                        fontWeight: unread ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                ],
              ),
            ),
            ...trail,
          ],
        ),
      ),
    );
  }
}

/// Chọn phòng ban (`.dsel`): một nút gọn "Tất cả phòng ban", bấm ra danh sách phòng ban.
class _DeptSelect extends StatelessWidget {
  const _DeptSelect({required this.store, required this.filter});
  final Store store;
  final int? filter;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final s = store;
    final cur = filter == null ? null : s.departments.firstWhere((d) => d['id'] == filter);
    Widget all() => Container(
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: n.line, borderRadius: BorderRadius.circular(6)),
      child: NeoIcon('grid', size: 13, color: n.tx),
    );
    return Builder(
      builder: (bc) => Hover(
        onTap: () => _open(bc, all),
        builder: (_, h) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: n.card2,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: h ? n.faint : n.line),
          ),
          child: Row(
            children: [
              cur == null ? all() : Dav(s, cur, size: 20, radius: 6),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  cur == null ? 'Tất cả phòng ban' : '${cur['name']}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: n.tx, height: 1.2),
                ),
              ),
              const SizedBox(width: 8),
              NeoIcon('chevD', size: 16, color: n.mut),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _open(BuildContext bc, Widget Function() all) async {
    final s = store;
    final box = bc.findRenderObject() as RenderBox;
    final r = box.localToGlobal(Offset.zero) & box.size;
    final pick = await showDialog<int>(
      context: bc,
      barrierColor: Colors.transparent,
      builder: (c) {
        final n = c.neo;
        Widget item(int v, Widget lead, String name, {bool on = false, bool locked = false}) => Hover(
          onTap: () => Navigator.pop(c, v),
          builder: (_, h) => Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            decoration: BoxDecoration(
              color: on
                  ? n.accSoft(.16)
                  : h
                  ? n.card2
                  : null,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                lead,
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13.5, fontWeight: on ? FontWeight.w600 : FontWeight.w400, color: locked ? n.mut : n.tx),
                  ),
                ),
                if (locked) NeoIcon('lock', size: 12, color: n.mut),
              ],
            ),
          ),
        );
        return Stack(
          children: [
            Positioned(
              left: r.left + 4,
              width: r.width - 8,
              top: r.bottom + 4,
              child: Container(
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .6),
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: n.card,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: n.line),
                  boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 36, offset: Offset(0, 16))],
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        item(-1, all(), 'Tất cả phòng ban', on: filter == null),
                        for (final d in s.departments) item(d['id'] as int, Dav(s, d, size: 20, radius: 6), '${d['name']}', on: filter == d['id'], locked: d['visible'] == false),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
    if (pick == null) return;
    deptFilter.value = pick == -1 ? null : pick;
    if (s.section != 'chat' && s.section != 'voice') s.go('chat');
  }
}

/// Thẻ cá nhân (`.me-dock`): khung trạng thái phòng thoại (khi đang trong phòng), thẻ người dùng (ảnh, tên + chức vụ, mic, loa, cài đặt),
/// dòng "Powered by NEOWORLD". Máy tính: nổi ở góc dưới, trải qua cột biểu tượng và cột kênh; trong phòng thoại viền sáng xanh.
class MeDock extends StatelessWidget {
  const MeDock(this.store, this.voice, {super.key, required this.onOpen, this.floating = true, this.powered = true, this.onGear});
  final Store store;
  final Voice voice;
  final VoidCallback onOpen;
  final VoidCallback? onGear;
  final bool floating, powered;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final s = store;
    final v = voice;
    final me = s.userById(s.myId);
    final muted = v.muted || v.deafened || v.noMic;
    final inVoice = v.chId != null;
    final glow = v.pending ? n.warn : n.good;
    final pos = [positions[s.me['position']] ?? '', if (s.me['isAdmin'] == true) 'Quản trị'].where((x) => x.isNotEmpty).join(' · ');
    final card = Padding(
      padding: floating ? const EdgeInsets.fromLTRB(8, 6, 6, 6) : const EdgeInsets.fromLTRB(14, 10, 8, 10),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => showProfile(context, s, s.myId),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Avatar(s, me, size: 32, online: s.live, dotBorder: floating ? n.card2 : n.side),
            ),
          ),
          SizedBox(width: floating ? 8 : 10),
          Expanded(
            child: Tooltip(
              message: '${me.name} · $pos',
              waitDuration: const Duration(milliseconds: 600),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          me.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: floating ? 14 : 13, fontWeight: FontWeight.w600, height: 1.3, color: n.tx),
                        ),
                      ),
                      if (roleStyles[s.me['position']] != null) ...[const SizedBox(width: 4), RoleIcon(s.me['position'] as String?, size: 13)],
                    ],
                  ),
                  Text(
                    pos,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, height: 1.3, color: n.mut),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(width: floating ? 4 : 6),
          Ib(muted ? 'micOff' : 'mic', tip: muted ? 'Bật micro' : 'Tắt micro', color: muted ? n.bad : null, hoverColor: muted ? n.bad : null, onTap: v.toggleMute),
          SizedBox(width: floating ? 2 : 6),
          Ib(v.deafened ? 'headOff' : 'head', tip: v.deafened ? 'Bật âm thanh' : 'Tắt âm thanh', color: v.deafened ? n.bad : null, hoverColor: v.deafened ? n.bad : null, onTap: v.toggleDeafen),
          SizedBox(width: floating ? 2 : 6),
          Ib('gear', tip: 'Cài đặt người dùng', onTap: onGear ?? () => s.go('settings')),
        ],
      ),
    );
    final logo = SvgPicture.asset(n.isDark ? 'assets/brand/neoworld-logo.svg' : 'assets/brand/neoworld-logo-sang.svg', height: floating ? 13 : 18);
    final pw = Container(
      padding: floating ? const EdgeInsets.fromLTRB(10, 4, 10, 5) : const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: n.line)),
      ),
      child: Row(
        mainAxisAlignment: floating ? MainAxisAlignment.center : MainAxisAlignment.start,
        children: [
          Text(
            'POWERED BY',
            style: TextStyle(fontSize: floating ? 10 : 11, letterSpacing: floating ? .4 : .44, color: n.faint),
          ),
          SizedBox(width: floating ? 5 : 6),
          logo,
        ],
      ),
    );
    final col = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        VoicePanel(s, v, onOpen: onOpen),
        if (!floating) Container(height: 1, color: n.line),
        card,
        if (powered) pw,
      ],
    );
    if (!floating) return Container(color: n.side, child: col);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 350),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: n.card2,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: inVoice ? Neo.mix(glow, .6, n.line) : n.line),
        boxShadow: [
          if (inVoice) ...[BoxShadow(color: glow.withValues(alpha: .35), spreadRadius: 1), BoxShadow(color: glow.withValues(alpha: .28), blurRadius: 22)],
          n.isDark ? const BoxShadow(color: Color(0x4D000000), blurRadius: 24, offset: Offset(0, 8)) : const BoxShadow(color: Color(0x1A141922), blurRadius: 14, offset: Offset(0, 4)),
        ],
      ),
      child: col,
    );
  }
}

/// Thẻ cá nhân thu nhỏ (rộng bằng thanh trái) ở các mục không có cột kênh: ảnh đại diện mở thẻ đầy đủ;
/// đang trong phòng thoại thì thêm nút mở phòng và nút micro.
class _MiniDock extends StatelessWidget {
  const _MiniDock(this.store, this.voice, {required this.onOpen});
  final Store store;
  final Voice voice;
  final VoidCallback onOpen;

  void _full(BuildContext context) => showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Đóng',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 120),
    pageBuilder: (ctx, _, _) => Stack(
      children: [
        Positioned(
          left: 76,
          bottom: 8,
          width: 76 + sideW - 16,
          child: Material(
            type: MaterialType.transparency,
            child: ListenableBuilder(
              listenable: Listenable.merge([store, voice]),
              builder: (ctx, _) => MeDock(
                store,
                voice,
                onOpen: () {
                  Navigator.pop(ctx);
                  onOpen();
                },
                onGear: () {
                  Navigator.pop(ctx);
                  store.go('settings');
                },
              ),
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final v = voice;
    final inVoice = v.chId != null;
    final glow = v.pending ? n.warn : n.good;
    final muted = v.muted || v.deafened || v.noMic;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: n.card2,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: inVoice ? Neo.mix(glow, .6, n.line) : n.line),
        boxShadow: [if (inVoice) BoxShadow(color: glow.withValues(alpha: .3), blurRadius: 14)],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          if (inVoice) ...[
            Ib('phone', tip: 'Mở phòng thoại', color: glow, hoverColor: glow, onTap: onOpen),
            Ib(muted ? 'micOff' : 'mic', tip: muted ? 'Bật micro' : 'Tắt micro', color: muted ? n.bad : null, hoverColor: muted ? n.bad : null, onTap: v.toggleMute),
          ],
          Hover(
            tip: 'Thẻ cá nhân',
            onTap: () => _full(context),
            builder: (_, _) => Avatar(store, store.userById(store.myId), size: 36, online: store.live, dotBorder: n.card2),
          ),
        ],
      ),
    );
  }
}

/// Dải "Mất kết nối" trên đầu nội dung khi WebSocket rớt quá 3 giây (tránh nháy lúc mới mở app); có mạng lại thì tự ẩn.
class OfflineBar extends StatefulWidget {
  const OfflineBar(this.store, {super.key, required this.child});
  final Store store;
  final Widget child;
  @override
  State<OfflineBar> createState() => _OfflineBarState();
}

class _OfflineBarState extends State<OfflineBar> {
  Timer? _t;
  bool _show = false;

  void _sync() {
    final s = widget.store;
    if (s.phase != Phase.ready || s.live) {
      _t?.cancel();
      _t = null;
      if (_show) setState(() => _show = false);
    } else if (!_show && _t == null) {
      _t = Timer(const Duration(seconds: 3), () {
        _t = null;
        if (mounted && !widget.store.live) setState(() => _show = true);
      });
    }
  }

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_sync);
    _sync();
  }

  @override
  void dispose() {
    widget.store.removeListener(_sync);
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_show)
          Semantics(
            liveRegion: true,
            child: Container(
              color: n.warn.withValues(alpha: .16),
              // điện thoại: chừa chỗ nút ☰ ở góc trên trái
              padding: EdgeInsets.fromLTRB(MediaQuery.sizeOf(context).width <= 760 ? 58 : 16, 7, 16, 7),
              child: Row(
                spacing: 8,
                children: [
                  NeoIcon('wifi', size: 16, color: n.warn),
                  Expanded(
                    child: Text('Mất kết nối. Tin đã tải vẫn xem được, chưa gửi được tin mới. Đang thử nối lại…', style: TextStyle(fontSize: 13, color: n.tx)),
                  ),
                ],
              ),
            ),
          ),
        Expanded(child: widget.child),
      ],
    );
  }
}

/// Bài thử chụp màn hình bật lên để thấy hộp hỏi thông báo (bình thường bài thử không hiện).
bool askNotifyInTests = false;

/// Lần đầu mở app trên máy tính: hỏi một lần có bật "Thông báo trên màn hình" không; trả lời nào cũng nhớ vào khoá `notify`.
class NotifyAsk extends StatefulWidget {
  const NotifyAsk({super.key});
  @override
  State<NotifyAsk> createState() => _NotifyAskState();
}

class _NotifyAskState extends State<NotifyAsk> {
  SharedPreferences? _p; // khác null: đang hỏi

  @override
  void initState() {
    super.initState();
    if (!desktopDrop || (Platform.environment.containsKey('FLUTTER_TEST') && !askNotifyInTests)) return;
    SharedPreferences.getInstance().then((p) {
      if (mounted && !p.containsKey('notify')) setState(() => _p = p);
    });
  }

  void _answer(bool on) {
    _p!.setBool('notify', on);
    setState(() => _p = null);
  }

  @override
  Widget build(BuildContext context) {
    if (_p == null) return const SizedBox.shrink();
    final n = context.neo;
    return Container(
      width: 340,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: n.card2,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: n.line),
        boxShadow: const [BoxShadow(color: Color(0x4D000000), blurRadius: 24, offset: Offset(0, 8))],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NeoIcon('bell', size: 20, color: n.acct),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Bật thông báo trên màn hình?',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: n.tx),
                ),
                const SizedBox(height: 4),
                Text('Để không lỡ tin nhắn riêng, lời nhắc tên bạn và việc được giao. Đổi lại ở Cài đặt → Giao diện.', style: TextStyle(fontSize: 13, height: 1.4, color: n.mut)),
                const SizedBox(height: 10),
                Row(
                  spacing: 8,
                  children: [
                    Btn('Bật', kind: BtnKind.primary, small: true, onTap: () => _answer(true)),
                    Btn('Để sau', small: true, onTap: () => _answer(false)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Cột thành viên của kênh (`.members`): "n/m đang trực tuyến", nhóm theo chức vụ ("CHỦ TỊCH — 1"), tên + phòng ban; người offline mờ.
class MembersPane extends StatelessWidget {
  const MembersPane(this.store, {super.key});
  final Store store;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final s = store;
    final ch = s.channelOf(s.conv);
    final team = ch?.teamId == null ? null : teamsOf(s).where((t) => t['id'] == ch!.teamId).firstOrNull;
    String deptKind(int? id) => s.departments.where((d) => d['id'] == id).firstOrNull?['kind'] as String? ?? 'normal';
    String deptName(int? id) => s.departments.where((d) => d['id'] == id).firstOrNull?['name'] as String? ?? '';
    // chPeople(): nhóm riêng → thành viên nhóm; kênh toàn công ty → mọi người; kênh phòng → người trong phòng + Ban lãnh đạo
    final people = s.users.values.where((u) {
      if (team != null) return ((team['members'] ?? []) as List).contains(u.id);
      return ch == null || ch.deptId == null || u.deptId == ch.deptId || deptKind(u.deptId) == 'leadership';
    }).toList();
    final humans = people.where((u) => !u.bot); // "n/m đang trực tuyến" không tính trợ lý AI
    final onN = humans.where((u) => s.online.contains(u.id)).length;
    return Container(
      decoration: BoxDecoration(
        color: n.side,
        border: Border(left: BorderSide(color: n.line)),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 16),
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 2),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: n.good, shape: BoxShape.circle),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '$onN/${humans.length} đang trực tuyến',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: n.mut),
                  ),
                ),
              ],
            ),
          ),
          for (final r in [...positions.keys, '#ai'])
            if (people.any((u) => r == '#ai' ? u.bot : (!u.bot && u.position == r))) ...[
              Padding(
                padding: const EdgeInsets.only(top: 16, bottom: 4),
                child: Row(
                  children: [
                    if (r == '#ai') ...[NeoIcon('sparkle', size: 14, color: const Color(0xFF8B74FF)), const SizedBox(width: 6)] else if (roleStyles[r] != null) ...[RoleIcon(r, size: 14), const SizedBox(width: 6)],
                    // tên nhóm dài thì cắt "…", số người luôn ở cuối cùng dòng
                    Flexible(
                      child: Text(
                        r == '#ai' ? 'TRỢ LÝ AI' : positions[r]!.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: .66, color: n.faint),
                      ),
                    ),
                    Text(
                      ' — ${people.where((u) => r == '#ai' ? u.bot : (!u.bot && u.position == r)).length}',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: .66, color: n.faint),
                    ),
                  ],
                ),
              ),
              for (final u in people.where((u) => r == '#ai' ? u.bot : (!u.bot && u.position == r)).toList()..sort((a, b) => (s.online.contains(b.id) ? 1 : 0) - (s.online.contains(a.id) ? 1 : 0)))
                Builder(
                  builder: (context) {
                    final on = s.online.contains(u.id);
                    final dn = deptName(u.deptId).isNotEmpty ? deptName(u.deptId) : positions[u.position] ?? '';
                    final sub = u.bot ? 'Trợ lý AI${dn.isEmpty ? '' : ' · $dn'}' : dn;
                    return Transform.translate(
                      offset: const Offset(-6, 0),
                      child: Hover(
                        onTap: () => showProfile(context, s, u.id),
                        tip: 'Xem hồ sơ ${u.name}',
                        builder: (_, h) => Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                          decoration: BoxDecoration(color: h ? n.card2 : null, borderRadius: BorderRadius.circular(8)),
                          child: Row(
                            children: [
                              Opacity(
                                opacity: on || h ? 1 : .45,
                                child: Avatar(s, u, size: 32, online: on),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            u.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, height: 1.3, color: on ? n.tx : n.mut),
                                          ),
                                        ),
                                        if (u.bot) ...[const SizedBox(width: 5), const AiTag(small: true)] else if (roleStyles[u.position] != null) ...[const SizedBox(width: 4), RoleIcon(u.position, size: 14)],
                                      ],
                                    ),
                                    Text(
                                      sub,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 12, height: 1.3, color: n.faint),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
        ],
      ),
    );
  }
}

/// Chọn một người trong công ty để nhắn riêng (openDmPicker() của web: "Tin nhắn mới").
class PeoplePicker extends StatefulWidget {
  const PeoplePicker(this.store, {super.key});
  final Store store;
  @override
  State<PeoplePicker> createState() => _PeoplePickerState();
}

class _PeoplePickerState extends State<PeoplePicker> {
  String _q = '';
  @override
  Widget build(BuildContext context) {
    final s = widget.store;
    final n = context.neo;
    String dept(User u) => s.departments.where((d) => d['id'] == u.deptId).firstOrNull?['name'] as String? ?? '';
    final k = foldVi(_q).replaceAll(RegExp(r'[^a-z0-9]+'), '');
    final list = s.users.values.where((u) => u.id != s.myId && !u.bot && (k.isEmpty || foldVi('${u.name} ${dept(u)}').replaceAll(RegExp(r'[^a-z0-9]+'), '').contains(k))).toList();
    return Dialog(
      alignment: const Alignment(0, -.55),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 460, maxHeight: MediaQuery.sizeOf(context).height * .72),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Tin nhắn mới',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18, color: n.tx),
                    ),
                  ),
                  Ib('x', tip: 'Đóng', onTap: () => Navigator.pop(context)),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 12),
                child: Text('Chọn người trong ${s.company['name'] ?? ''} để nhắn riêng.', style: TextStyle(fontSize: 14, color: n.mut)),
              ),
              TextField(
                autofocus: true,
                style: TextStyle(fontSize: 15, color: n.tx),
                decoration: InputDecoration(
                  hintText: 'Tìm theo tên hoặc phòng ban',
                  hintStyle: TextStyle(color: n.faint, fontSize: 15),
                  prefixIcon: Padding(
                    padding: const EdgeInsets.only(left: 12, right: 8),
                    child: NeoIcon('search', size: 18, color: n.faint),
                  ),
                  prefixIconConstraints: const BoxConstraints(minWidth: 38),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: n.acc),
                  ),
                ),
                onChanged: (v) => setState(() => _q = v),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final u in list)
                      Hover(
                        onTap: () => Navigator.of(context).pop(u.id),
                        builder: (_, h) => Container(
                          margin: const EdgeInsets.only(bottom: 2),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(color: h ? n.card2 : null, borderRadius: BorderRadius.circular(10)),
                          child: Row(
                            children: [
                              Avatar(s, u, size: 34, online: s.online.contains(u.id), dotBorder: h ? n.card2 : n.card),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      u.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: n.tx),
                                    ),
                                    Text(
                                      '${positions[u.position] ?? ''} · ${dept(u)}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 12, color: n.mut),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (list.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
                        child: Text('Không tìm thấy ai.', style: TextStyle(color: n.mut)),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dán (hoặc quét trên điện thoại) link mời (/join/…) hay link/mã đăng nhập QR (/ql/…) khi đã ở trong công ty.
Future<void> pasteLink(BuildContext context, Store store) async {
  final c = TextEditingController();
  final v = await showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Dán link mời hoặc mã QR'),
      content: SizedBox(width: 420, child: linkField(d, c, const InputDecoration(hintText: 'https://…/join/… hoặc https://…/ql/…'))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('Huỷ')),
        FilledButton(onPressed: () => Navigator.pop(d, c.text), child: const Text('Tiếp tục')),
      ],
    ),
  );
  c.dispose();
  if (v == null || !context.mounted) return;
  final l = parseLink(v);
  if (l?.$1 == 'join') {
    await askJoin(context, store, l!.$2);
  } else if (l?.$1 == 'ql') {
    await approveQrLogin(context, store, v);
  } else {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Không nhận ra link. Dán link mời (/join/…) hoặc link đăng nhập QR (/ql/…).')));
  }
}

/// Ngăn kéo thành viên khi cửa sổ ≤ 1100px (`.members` trượt từ phải của web, rộng min(300, 86vw)): nút thành viên ở đầu kênh gọi hàm này.
Future<void> showMembersDrawer(BuildContext context, Store store) => showGeneralDialog(
  context: context,
  barrierDismissible: true,
  barrierLabel: 'Đóng',
  barrierColor: const Color(0x73000000),
  transitionDuration: const Duration(milliseconds: 220),
  pageBuilder: (c, _, _) => Align(
    alignment: Alignment.centerRight,
    child: SizedBox(
      width: (MediaQuery.sizeOf(c).width * .86).clamp(0.0, 300.0),
      height: double.infinity,
      child: Material(
        color: c.neo.side,
        elevation: 0,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            boxShadow: [BoxShadow(color: Color(0x59000000), blurRadius: 50, offset: Offset(-20, 0))],
          ),
          child: ListenableBuilder(listenable: store, builder: (_, _) => MembersPane(store)),
        ),
      ),
    ),
  ),
  transitionBuilder: (_, a, _, child) => SlideTransition(
    position: Tween(begin: const Offset(1.05, 0), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.ease)),
    child: child,
  ),
);

/// Cột bên phải khi xem tin nhắn riêng (renderDmProfile() của web): thẻ hồ sơ người kia + ghi chú riêng tư.
class DmProfilePane extends StatelessWidget {
  const DmProfilePane(this.store, {super.key});
  final Store store;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final s = store;
    final t = s.dmOf(s.conv);
    if (t == null) return const SizedBox.shrink();
    final u = s.users[t.otherId];
    final o = {...t.other, ...?u?.j};
    final dept = s.departments.where((d) => d['id'] == u?.deptId).firstOrNull?['name'] ?? '';
    final cos = ((t.other['companies'] ?? []) as List).join(', ');
    return Container(
      decoration: BoxDecoration(
        color: n.side,
        border: Border(left: BorderSide(color: n.line)),
      ),
      child: ListView(
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          Container(
            color: n.card2,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 102,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(left: -16, right: -16, top: 0, height: 64, child: ColoredBox(color: avColors[t.otherId % avColors.length])),
                      Positioned(
                        left: 0,
                        top: 26,
                        child: Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            boxShadow: [BoxShadow(color: n.card2, spreadRadius: 5)],
                          ),
                          child: SizedBox.square(
                            dimension: 76,
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Avatar(s, User(o), size: 76),
                                Positioned(right: -1, bottom: -1, child: StatusDot(s.online.contains(t.otherId), size: 16, borderWidth: 3, border: n.card2)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(
                        '${o['name'] ?? ''}',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: n.tx),
                      ),
                      if (u != null) Text('${positions[u.position] ?? ''} · $dept', style: TextStyle(fontSize: 13, color: n.mut)),
                      if ('${o['about'] ?? ''}'.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text('${o['about']}', style: TextStyle(fontSize: 13, height: 1.5, color: n.tx)),
                        ),
                      Padding(
                        padding: const EdgeInsets.only(top: 14, bottom: 4),
                        child: Text(
                          'CÔNG TY',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: .66, color: n.faint),
                        ),
                      ),
                      Text(cos.isEmpty ? '—' : cos, style: TextStyle(fontSize: 13, color: n.mut)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 10, 0),
            child: Text.rich(
              TextSpan(
                children: [
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: NeoIcon('lock', size: 13, color: n.faint),
                  ),
                  const TextSpan(text: ' Tin nhắn riêng chỉ hai người đọc được. Quản trị viên và Ban lãnh đạo không xem được.'),
                ],
              ),
              style: TextStyle(fontSize: 12, height: 1.5, color: n.faint),
            ),
          ),
        ],
      ),
    );
  }
}
