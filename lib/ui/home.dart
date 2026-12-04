import 'package:flutter/services.dart';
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
import 'jobs.dart';
import 'people.dart';
import 'requests.dart';
import 'tasks.dart';
import 'voice.dart';
import 'common.dart';
import 'profile.dart';
import 'scan.dart';

/// Các mục của app, theo đúng quy tắc hiện mục của web (renderRail / MORE_VIEWS).
List<(String, String, IconData)> visibleSections(Store s) {
  final me = s.me;
  final f = s.features;
  final admin = me['isAdmin'] == true;
  final leadership = s.departments.any((d) => d['id'] == me['deptId'] && d['kind'] == 'leadership');
  final canDash = admin || leadership;
  return [
    ('home', 'Trang chủ', Icons.home_outlined),
    ('chat', 'Chat', Icons.chat_bubble_outline),
    ('tasks', 'Công việc', Icons.task_alt),
    ('calendar', 'Lịch', Icons.calendar_month_outlined),
    ('requests', f['attendance'] == true ? 'Chấm công' : 'Đơn từ', f['attendance'] == true ? Icons.schedule : Icons.edit_note),
    ('drive', 'Kho file', Icons.folder_outlined),
    if (f['jobs'] == true) ('jobs', 'Tìm việc', Icons.work_outline),
    if (me['canContracts'] == true) ('contracts', 'Hợp đồng', Icons.handshake_outlined),
    if (me['isHr'] == true || admin) ('people', 'Nhân sự', Icons.groups_outlined),
    if (canDash && f['money'] == true) ('cash', 'Thu chi', Icons.payments_outlined),
    if (canDash) ('dash', 'Dashboard', Icons.insights_outlined),
    if (admin) ('admin', 'Quản trị', Icons.admin_panel_settings_outlined),
    if (admin && f['plans'] == true) ('plan', 'Gói', Icons.workspace_premium_outlined),
    if (me['isPlatformAdmin'] == true) ('platform', 'Nền tảng', Icons.public),
  ];
}

/// Khung chính. Máy tính / máy tính bảng: thanh mục | nội dung mục (chat thì thêm cột kênh + thành viên).
/// Điện thoại (< 760px): thanh mục ở dưới; chat là danh sách kênh, chạm vào thì mở chat toàn màn hình.
class HomeScreen extends StatelessWidget {
  const HomeScreen(this.store, this.voice, {super.key});
  final Store store;
  final Voice voice;

  /// Phòng thoại nằm trong mục Trò chuyện (như web): thanh mục vẫn sáng "Trò chuyện".
  String get _sec => store.section == 'voice' ? 'chat' : store.section;

  int _badge(String sec) => switch (sec) {
        'chat' => store.unread.values.fold(0, (a, b) => a + b),
        'tasks' || 'requests' || 'calendar' => store.badges[sec] ?? 0,
        'people' => (store.boot['hrPending'] ?? 0) as int,
        _ => 0,
      };

  @override
  Widget build(BuildContext context) {
    void search() => showDialog(context: context, builder: (_) => SearchDialog(store));
    // Ctrl+K (Cmd+K trên Mac) mở tìm tin nhắn ở mọi mục, như web
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyK, control: true): search, const SingleActivator(LogicalKeyboardKey.keyK, meta: true): search},
      child: Focus(autofocus: true, child: _layout()),
    );
  }

  Widget _layout() {
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 760;
      final n = context.neo;
      final sections = visibleSections(store);
      if (!wide) {
        final idx = sections.indexWhere((x) => x.$1 == _sec).clamp(0, 4);
        return Scaffold(
          body: SafeArea(child: _content(context, wide: false)),
          bottomNavigationBar: NavigationBar(
            selectedIndex: idx,
            onDestinationSelected: (i) => i < 4 ? store.go(sections[i].$1) : _more(context, sections),
            destinations: [
              for (final x in sections.take(4)) NavigationDestination(icon: Badge(isLabelVisible: _badge(x.$1) > 0, label: Text('${_badge(x.$1)}'), child: Icon(x.$3)), label: x.$2),
              const NavigationDestination(icon: Icon(Icons.more_horiz), label: 'Thêm'),
            ],
          ),
        );
      }
      return Scaffold(
        body: Row(children: [
          SectionRail(store, sections: sections, badge: _badge, current: _sec),
          VerticalDivider(width: 1, color: n.line),
          Expanded(child: _content(context, wide: true, maxWidth: c.maxWidth)),
        ]),
      );
    });
  }

  Widget _content(BuildContext context, {required bool wide, double maxWidth = 0}) {
    final n = context.neo;
    switch (store.section) {
      case 'voice' when wide && voice.viewing != null:
        return Row(children: [
          SizedBox(width: 264, child: _side(context, wide: true)),
          VerticalDivider(width: 1, color: n.line),
          Expanded(child: VoiceStage(store, voice)),
        ]);
      case 'chat' || 'voice':
        if (!wide) return _side(context, wide: false);
        return Row(children: [
          SizedBox(width: 264, child: _side(context, wide: true)),
          VerticalDivider(width: 1, color: n.line),
          Expanded(child: ChatPane(store)),
          if (maxWidth >= 1180) ...[VerticalDivider(width: 1, color: n.line), SizedBox(width: 240, child: MembersPane(store))],
        ]);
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
      case 'settings':
        return SettingsPage(store);
      case 'plan':
        return PlanPage(store);
      case 'platform':
        return PlatformPage(store);
      default:
        final all = visibleSections(store);
        final sec = all.firstWhere((x) => x.$1 == store.section, orElse: () => all.first);
        return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(sec.$3, size: 48, color: n.faint),
            const SizedBox(height: 12),
            Text(sec.$2, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
            const SizedBox(height: 6),
            Text('Mục này đang được viết lại cho app mới.', style: TextStyle(color: n.mut)),
          ]),
        );
    }
  }

  Future<void> _more(BuildContext context, List<(String, String, IconData)> sections) async {
    final pick = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final x in sections.skip(4)) ListTile(leading: Icon(x.$3), title: Text(x.$2), onTap: () => Navigator.pop(c, x.$1)),
          ListTile(leading: const Icon(Icons.settings_outlined), title: const Text('Cài đặt'), onTap: () => Navigator.pop(c, 'settings')),
          ListTile(leading: const Icon(Icons.link), title: const Text('Dán link mời hoặc mã QR'), onTap: () => Navigator.pop(c, '#link')),
          ListTile(leading: const Icon(Icons.brightness_6_outlined), title: const Text('Đổi giao diện sáng / tối'), onTap: () => Navigator.pop(c, '#theme')),
          ListTile(leading: const Icon(Icons.logout), title: const Text('Đăng xuất'), onTap: () => Navigator.pop(c, '#logout')),
        ]),
      ),
    );
    if (pick == null || !context.mounted) return;
    if (pick == '#theme') return store.toggleTheme(Theme.of(context).brightness == Brightness.dark);
    if (pick == '#logout') return store.logout();
    if (pick == '#link') return pasteLink(context, store);
    store.go(pick);
  }

  Widget _side(BuildContext context, {required bool wide}) => ChannelSidebar(
    store,
    voice,
    onOpen: wide ? store.open : (key) => _openMobile(context, key),
    onVoice: (id, {join = true}) => _voice(context, id, wide: wide, join: join),
    showCompanies: !wide,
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
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => Scaffold(body: SafeArea(child: VoiceStage(store, voice, showBack: true)))));
    }
  }

  Future<void> _openMobile(BuildContext context, String key) async {
    store.open(key);
    if (!context.mounted) return;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => Scaffold(body: SafeArea(child: ChatPane(store, showBack: true)))));
  }
}

/// Thanh mục bên trái (máy tính): công ty ở trên, các mục có chấm đỏ, mình ở dưới.
class SectionRail extends StatelessWidget {
  const SectionRail(this.store, {super.key, required this.sections, required this.badge, required this.current});
  final Store store;
  final String current;
  final List<(String, String, IconData)> sections;
  final int Function(String) badge;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final co = store.company;
    final me = store.userById(store.myId);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: 76,
      color: n.rail,
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(children: [
        PopupMenuButton<int>(
          tooltip: store.companies.length > 1 ? 'Đổi công ty' : (co['name'] as String? ?? ''),
          enabled: store.companies.length > 1,
          onSelected: store.switchCompany,
          itemBuilder: (_) => [for (final x in store.companies) PopupMenuItem(value: x['id'] as int, child: Text(x['name'] as String))],
          child: Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), color: n.card2, border: Border.all(color: n.acc, width: 2)),
            clipBehavior: Clip.antiAlias,
            alignment: Alignment.center,
            child: co['avatar'] != null
                ? Image.network(store.api.abs(co['avatar'] as String), headers: store.api.authHeaders, fit: BoxFit.cover, width: 46, height: 46)
                : Text(((co['name'] as String?) ?? '?').characters.first.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
          ),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: SingleChildScrollView(
            child: Column(children: [for (final x in sections) _RailBtn(icon: x.$3, label: x.$2, on: current == x.$1, badge: badge(x.$1), onTap: () => store.go(x.$1))]),
          ),
        ),
        IconButton(tooltip: dark ? 'Giao diện sáng' : 'Giao diện tối', onPressed: () => store.toggleTheme(dark), icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined, color: n.mut)),
        PopupMenuButton<String>(
          tooltip: me.name,
          onSelected: (v) => switch (v) {
            'logout' => store.logout(),
            'link' => pasteLink(context, store),
            _ => store.go(v),
          },
          itemBuilder: (_) => [
            PopupMenuItem(enabled: false, child: Text(me.name, style: const TextStyle(fontWeight: FontWeight.w700))),
            const PopupMenuItem(value: 'settings', child: Text('Cài đặt')),
            const PopupMenuItem(value: 'link', child: Text('Dán link mời hoặc mã QR')),
            const PopupMenuItem(value: 'logout', child: Text('Đăng xuất')),
          ],
          child: Avatar(store, me, size: 38, online: store.live),
        ),
      ]),
    );
  }
}

class _RailBtn extends StatelessWidget {
  const _RailBtn({required this.icon, required this.label, required this.on, required this.badge, required this.onTap});
  final IconData icon;
  final String label;
  final bool on;
  final int badge;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          width: 64,
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(color: on ? n.acc.withValues(alpha: .14) : null, borderRadius: BorderRadius.circular(12)),
          child: Column(children: [
            Badge(isLabelVisible: badge > 0, label: Text(badge > 99 ? '99+' : '$badge'), backgroundColor: n.acc, child: Icon(icon, color: on ? n.acct : n.mut)),
            const SizedBox(height: 3),
            Text(label, style: TextStyle(fontSize: 11, fontWeight: on ? FontWeight.w700 : FontWeight.w500, color: on ? n.tx : n.mut), maxLines: 1, overflow: TextOverflow.ellipsis),
          ]),
        ),
      ),
    );
  }
}

class ChannelSidebar extends StatelessWidget {
  const ChannelSidebar(this.store, this.voice, {super.key, required this.onOpen, required this.onVoice, this.showCompanies = false});
  final Store store;
  final Voice voice;
  final void Function(String key) onOpen;
  final void Function(Object id, {bool join}) onVoice;
  final bool showCompanies;

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final groups = <String, List<Channel>>{};
    for (final ch in store.channels.where((c) => c.teamId == null)) {
      final g = ch.deptId == null
          ? 'Toàn công ty'
          : (store.departments.where((d) => d['id'] == ch.deptId).firstOrNull?['name'] as String? ?? 'Phòng ban');
      (groups[g] ??= []).add(ch);
    }
    final dms = store.dms.take(12).toList();
    return Container(
      color: n.side,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        store.company['name'] as String? ?? '',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(store.company['planName'] as String? ?? '', style: TextStyle(color: n.mut, fontSize: 12)),
                    ],
                  ),
                ),
                if (store.me['isAdmin'] == true || store.departments.any((d) => d['canManage'] == true))
                  IconButton(
                    tooltip: 'Cài đặt công ty',
                    onPressed: () => store.go('company'),
                    icon: Icon(Icons.settings_outlined, color: n.mut, size: 20),
                  ),
                if (showCompanies && store.companies.length > 1)
                  PopupMenuButton<int>(
                    tooltip: 'Đổi công ty',
                    icon: const Icon(Icons.swap_horiz),
                    onSelected: store.switchCompany,
                    itemBuilder: (_) => [for (final co in store.companies) PopupMenuItem(value: co['id'] as int, child: Text(co['name'] as String))],
                  ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              children: [
                _SectionHead(
                  'Tin nhắn riêng',
                  action: IconButton(
                    tooltip: 'Nhắn riêng cho ai đó',
                    visualDensity: VisualDensity.compact,
                    iconSize: 18,
                    onPressed: () => _newDm(context),
                    icon: Icon(Icons.add, color: n.mut),
                  ),
                ),
                if (dms.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 2, 10, 6),
                    child: Text('Chưa có cuộc trò chuyện nào', style: TextStyle(color: n.faint, fontSize: 13)),
                  ),
                for (final t in dms)
                  _ConvTile(
                    store,
                    'd:${t.id}',
                    onOpen: onOpen,
                    leading: Avatar(store, store.userById(t.otherId), size: 22, online: store.online.contains(t.otherId)),
                    label: t.other['name'] as String? ?? '',
                  ),
                for (final e in groups.entries) ...[
                  _SectionHead(e.key),
                  for (final ch in e.value) _chan(context, ch),
                ],
                ..._teams(context),
                const SizedBox(height: 8),
              ],
            ),
          ),
          ListenableBuilder(listenable: voice, builder: (_, _) => VoicePanel(store, voice, onOpen: () => onVoice(voice.chId!, join: false))),
          _MeBar(store),
        ],
      ),
    );
  }

  Widget _chan(BuildContext context, Channel ch) {
    return ch.isVoice
        ? ListenableBuilder(listenable: voice, builder: (_, _) => VoiceChannelTile(store, voice, ch, onOpen: () => onVoice(ch.id)))
        : _ConvTile(store, 'c:${ch.id}', onOpen: onOpen, leading: null, label: ch.name);
  }

  /// Nhóm riêng tư, như teamsSection() của web: đầu mục có khiên (truy cập khẩn cấp) và +, mỗi nhóm một tiêu đề có bánh răng.
  List<Widget> _teams(BuildContext context) {
    final n = context.neo;
    final ts = teamsOf(store);
    return [
      _SectionHead(
        'Nhóm riêng tư',
        action: Row(mainAxisSize: MainAxisSize.min, children: [
          if (canEmergencyOf(store))
            IconButton(
              tooltip: 'Tất cả nhóm trong công ty',
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              onPressed: () => showAllTeamsDialog(context, store),
              icon: Icon(Icons.shield_outlined, color: n.mut),
            ),
          IconButton(
            tooltip: 'Tạo nhóm riêng',
            visualDensity: VisualDensity.compact,
            iconSize: 18,
            onPressed: () => showTeamDialog(context, store),
            icon: Icon(Icons.add, color: n.mut),
          ),
        ]),
      ),
      if (ts.isEmpty)
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => showTeamDialog(context, store),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
            child: Row(children: [
              Icon(Icons.lock_outline, size: 16, color: n.faint),
              const SizedBox(width: 8),
              Expanded(child: Text('Tạo nhóm cho dự án. Chỉ người được mời mới thấy, kể cả Ban lãnh đạo.', style: TextStyle(color: n.faint, fontSize: 13))),
            ]),
          ),
        ),
      for (final t in ts) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 0, 0),
          child: Row(children: [
            Icon(Icons.groups_outlined, size: 16, color: n.mut),
            const SizedBox(width: 6),
            Expanded(child: Text(t['name'] as String? ?? '', overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
            if (t['readOnly'] == true)
              Tooltip(message: 'Bạn đang xem bằng truy cập khẩn cấp', child: Icon(Icons.visibility_outlined, size: 14, color: n.bad)),
            IconButton(
              tooltip: 'Cài đặt nhóm',
              visualDensity: VisualDensity.compact,
              iconSize: 16,
              onPressed: () => showTeamDialog(context, store, teamId: t['id'] as int),
              icon: Icon(Icons.settings_outlined, color: n.faint),
            ),
          ]),
        ),
        for (final ch in [...store.channels.where((c) => c.teamId == t['id'] && !c.isVoice), ...store.channels.where((c) => c.teamId == t['id'] && c.isVoice)])
          _chan(context, ch),
      ],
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

class _SectionHead extends StatelessWidget {
  const _SectionHead(this.text, {this.action});
  final String text;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(8, 14, action == null ? 8 : 0, action == null ? 4 : 0),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: TextStyle(color: context.neo.mut, fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ),
        ?action,
      ],
    ),
  );
}

class _ConvTile extends StatelessWidget {
  const _ConvTile(this.store, this.convKey, {required this.onOpen, required this.leading, required this.label});
  final Store store;
  final String? convKey; // null: phòng thoại
  final void Function(String key) onOpen;
  final Widget? leading;
  final String label;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final on = convKey != null && store.conv == convKey && MediaQuery.sizeOf(context).width >= 760;
    final un = convKey == null ? 0 : store.unread[convKey] ?? 0;
    final strong = un > 0 || on;
    return Material(
      color: on ? n.card2 : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => onOpen(convKey ?? ''),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            children: [
              leading ?? Icon(Icons.tag, size: 18, color: strong ? n.tx : n.faint),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: strong ? n.tx : n.mut, fontWeight: un > 0 ? FontWeight.w700 : FontWeight.w500),
                ),
              ),
              if (un > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(color: n.acc, borderRadius: BorderRadius.circular(9)),
                  child: Text(
                    un > 99 ? '99+' : '$un',
                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Chọn một người trong công ty (để nhắn riêng).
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
    final fold = foldVi(_q);
    final list = s.users.values.where((u) => u.id != s.myId && !u.bot && foldVi(u.name).contains(fold)).toList()..sort((a, b) => a.name.compareTo(b.name));
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 520),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Nhắn riêng', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
              const SizedBox(height: 12),
              TextField(
                autofocus: true,
                decoration: const InputDecoration(hintText: 'Tìm theo tên', prefixIcon: Icon(Icons.search)),
                onChanged: (v) => setState(() => _q = v),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final u in list)
                      ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                        leading: Avatar(s, u, size: 34, online: s.online.contains(u.id)),
                        title: Text(u.name),
                        onTap: () => Navigator.of(context).pop(u.id),
                      ),
                    if (list.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          'Không có ai khớp',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: context.neo.mut),
                        ),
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

class _MeBar extends StatelessWidget {
  const _MeBar(this.store);
  final Store store;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final me = store.userById(store.myId);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      decoration: BoxDecoration(
        color: n.card,
        border: Border(top: BorderSide(color: n.line)),
      ),
      child: Row(
        children: [
          Avatar(store, me, size: 34, online: store.live),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  me.name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(store.live ? 'Đang trực tuyến' : 'Đang nối lại…', style: TextStyle(color: store.live ? n.mut : n.bad, fontSize: 12)),
              ],
            ),
          ),
          IconButton(
            tooltip: dark ? 'Giao diện sáng' : 'Giao diện tối',
            onPressed: () => store.toggleTheme(dark),
            icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined, color: n.mut, size: 20),
          ),
          IconButton(
            tooltip: 'Cài đặt',
            onPressed: () => store.go('settings'),
            icon: Icon(Icons.settings_outlined, color: n.mut, size: 20),
          ),
          IconButton(
            tooltip: 'Đăng xuất',
            onPressed: store.logout,
            icon: Icon(Icons.logout, color: n.mut, size: 20),
          ),
        ],
      ),
    );
  }
}

class MembersPane extends StatelessWidget {
  const MembersPane(this.store, {super.key});
  final Store store;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final list = store.users.values.toList()..sort((a, b) => (store.online.contains(b.id) ? 1 : 0) - (store.online.contains(a.id) ? 1 : 0));
    final on = list.where((u) => store.online.contains(u.id)).length;
    return Container(
      color: n.side,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Text(
            '$on/${list.length} đang trực tuyến',
            style: TextStyle(color: n.mut, fontSize: 12, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          for (final u in list)
            Opacity(
              opacity: store.online.contains(u.id) ? 1 : .5,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => showProfile(context, store, u.id),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
                  child: Row(
                    children: [
                      Avatar(store, u, size: 30, online: store.online.contains(u.id)),
                      const SizedBox(width: 10),
                      Expanded(child: Text(u.name, overflow: TextOverflow.ellipsis)),
                    ],
                  ),
                ),
              ),
            ),
        ],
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
      content: SizedBox(
        width: 420,
        child: linkField(d, c, const InputDecoration(hintText: 'https://…/join/… hoặc https://…/ql/…')),
      ),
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
