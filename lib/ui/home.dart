import 'package:material_ui/material_ui.dart';

import '../store.dart';
import '../theme.dart';
import 'chat.dart';
import 'common.dart';

/// Khung chính. Máy tính / máy tính bảng: cột công ty | cột kênh | chat | thành viên.
/// Điện thoại (< 760px): danh sách kênh, chạm vào thì mở chat toàn màn hình.
class HomeScreen extends StatelessWidget {
  const HomeScreen(this.store, {super.key});
  final Store store;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 760;
        if (!wide) {
          return Scaffold(body: SafeArea(child: ChannelSidebar(store, onOpen: (key) => _openMobile(context, key), showCompanies: true)));
        }
        return Scaffold(
          body: Row(
            children: [
              if (store.companies.length > 1) CompanyRail(store),
              SizedBox(width: 264, child: ChannelSidebar(store, onOpen: store.open)),
              VerticalDivider(width: 1, color: context.neo.line),
              Expanded(child: ChatPane(store)),
              if (c.maxWidth >= 1100) ...[VerticalDivider(width: 1, color: context.neo.line), SizedBox(width: 240, child: MembersPane(store))],
            ],
          ),
        );
      },
    );
  }

  Future<void> _openMobile(BuildContext context, String key) async {
    store.open(key);
    if (!context.mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(body: SafeArea(child: ChatPane(store, showBack: true))),
      ),
    );
  }
}

class CompanyRail extends StatelessWidget {
  const CompanyRail(this.store, {super.key});
  final Store store;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Container(
      width: 72,
      color: n.rail,
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        children: [
          for (final co in store.companies)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Tooltip(
                message: co['name'] as String,
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => store.switchCompany(co['id'] as int),
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(co['id'] == store.company['id'] ? 14 : 24),
                      color: n.card2,
                      border: co['id'] == store.company['id'] ? Border.all(color: n.acc, width: 2) : null,
                    ),
                    clipBehavior: Clip.antiAlias,
                    alignment: Alignment.center,
                    child: co['avatar'] != null
                        ? Image.network(store.api.abs(co['avatar'] as String), headers: store.api.authHeaders, fit: BoxFit.cover, width: 48, height: 48)
                        : Text((co['name'] as String).characters.first.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class ChannelSidebar extends StatelessWidget {
  const ChannelSidebar(this.store, {super.key, required this.onOpen, this.showCompanies = false});
  final Store store;
  final void Function(String key) onOpen;
  final bool showCompanies;

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final groups = <String, List<Channel>>{};
    for (final ch in store.channels) {
      final g = ch.teamId != null
          ? 'Nhóm riêng tư'
          : ch.deptId == null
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
                  for (final ch in e.value)
                    ch.isVoice
                        ? _ConvTile(
                            store,
                            null,
                            onOpen: (_) =>
                                ScaffoldMessenger.of(context)
                                    .showSnackBar(const SnackBar(content: Text('Phòng thoại mới (LiveKit) có ở bước 2. Trong lúc chờ, vào phòng thoại bằng app cũ hoặc trang web.'))),
                            leading: Icon(Icons.volume_up_outlined, size: 18, color: n.faint),
                            label: ch.name,
                          )
                        : _ConvTile(store, 'c:${ch.id}', onOpen: onOpen, leading: null, label: ch.name),
                ],
                const SizedBox(height: 8),
              ],
            ),
          ),
          _MeBar(store),
        ],
      ),
    );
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
                onTap: u.id == store.myId || u.bot ? null : () => store.openDmWith(u.id),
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
