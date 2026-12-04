import 'package:material_ui/material_ui.dart';

import '../store.dart';
import '../theme.dart';
import 'chat.dart';
import 'common.dart';

/// Khung chính. Máy tính / máy tính bảng: cột công ty | cột kênh | chat | thành viên.
/// Điện thoại (< 760px): danh sách kênh, chạm vào kênh thì mở chat toàn màn hình.
class HomeScreen extends StatelessWidget {
  const HomeScreen(this.store, {super.key});
  final Store store;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 760;
      if (!wide) return Scaffold(body: SafeArea(child: ChannelSidebar(store, onOpen: (id) => _openMobile(context, id), showCompanies: true)));
      return Scaffold(
        body: Row(children: [
          CompanyRail(store),
          SizedBox(width: 260, child: ChannelSidebar(store)),
          Expanded(child: ChatPane(store)),
          if (c.maxWidth >= 1100) SizedBox(width: 240, child: MembersPane(store)),
        ]),
      );
    });
  }

  Future<void> _openMobile(BuildContext context, int id) async {
    await store.openChannel(id);
    if (!context.mounted) return;
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => Scaffold(body: SafeArea(child: ChatPane(store, showBack: true)))));
  }
}

class CompanyRail extends StatelessWidget {
  const CompanyRail(this.store, {super.key});
  final Store store;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => Container(
        width: 72,
        color: n.rail,
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(children: [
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
        ]),
      ),
    );
  }
}

class ChannelSidebar extends StatelessWidget {
  const ChannelSidebar(this.store, {super.key, this.onOpen, this.showCompanies = false});
  final Store store;
  final void Function(int id)? onOpen;
  final bool showCompanies;

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final groups = <String, List<Channel>>{};
        for (final ch in store.channels) {
          final g = ch.teamId != null
              ? 'Nhóm riêng tư'
              : ch.deptId == null
                  ? 'Toàn công ty'
                  : (store.departments.where((d) => d['id'] == ch.deptId).firstOrNull?['name'] as String? ?? 'Phòng ban');
          (groups[g] ??= []).add(ch);
        }
        return Container(
          color: n.side,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(store.company['name'] as String? ?? '', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16), overflow: TextOverflow.ellipsis),
                    Text(store.company['planName'] as String? ?? '', style: TextStyle(color: n.mut, fontSize: 12)),
                  ]),
                ),
                if (showCompanies && store.companies.length > 1)
                  PopupMenuButton<int>(
                    tooltip: 'Đổi công ty',
                    icon: const Icon(Icons.swap_horiz),
                    onSelected: store.switchCompany,
                    itemBuilder: (_) => [for (final co in store.companies) PopupMenuItem(value: co['id'] as int, child: Text(co['name'] as String))],
                  ),
              ]),
            ),
            Expanded(
              child: ListView(padding: const EdgeInsets.symmetric(horizontal: 8), children: [
                for (final e in groups.entries) ...[
                  Padding(padding: const EdgeInsets.fromLTRB(8, 14, 8, 4), child: Text(e.key, style: TextStyle(color: n.mut, fontSize: 12, fontWeight: FontWeight.w700))),
                  for (final ch in e.value) _ChannelTile(store, ch, onOpen: onOpen),
                ],
              ]),
            ),
            _MeBar(store),
          ]),
        );
      },
    );
  }
}

class _ChannelTile extends StatelessWidget {
  const _ChannelTile(this.store, this.ch, {this.onOpen});
  final Store store;
  final Channel ch;
  final void Function(int id)? onOpen;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final on = store.channelId == ch.id && onOpen == null;
    final un = store.unread[ch.id] ?? 0;
    return Material(
      color: on ? n.card2 : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () {
          if (ch.isVoice) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Phòng thoại có ở bước tiếp theo của app mới. Trong lúc chờ, vào phòng thoại bằng app cũ hoặc trang web.')));
            return;
          }
          if (onOpen != null) {
            onOpen!(ch.id);
          } else {
            store.openChannel(ch.id);
          }
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(children: [
            Icon(ch.isVoice ? Icons.volume_up_outlined : Icons.tag, size: 18, color: un > 0 || on ? n.tx : n.faint),
            const SizedBox(width: 8),
            Expanded(child: Text(ch.name, overflow: TextOverflow.ellipsis, style: TextStyle(color: un > 0 || on ? n.tx : n.mut, fontWeight: un > 0 ? FontWeight.w700 : FontWeight.w500))),
            if (un > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(color: n.acc, borderRadius: BorderRadius.circular(9)),
                child: Text(un > 99 ? '99+' : '$un', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
              ),
          ]),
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
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      decoration: BoxDecoration(color: n.card, border: Border(top: BorderSide(color: n.line))),
      child: Row(children: [
        Avatar(store, me, size: 34, online: store.live),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(me.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(store.live ? 'Đang trực tuyến' : 'Đang nối lại…', style: TextStyle(color: store.live ? n.mut : n.bad, fontSize: 12)),
          ]),
        ),
        IconButton(
          tooltip: Theme.of(context).brightness == Brightness.dark ? 'Giao diện sáng' : 'Giao diện tối',
          onPressed: () => store.toggleTheme(Theme.of(context).brightness == Brightness.dark),
          icon: Icon(Theme.of(context).brightness == Brightness.dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined, color: n.mut, size: 20),
        ),
        IconButton(tooltip: 'Đăng xuất', onPressed: store.logout, icon: Icon(Icons.logout, color: n.mut, size: 20)),
      ]),
    );
  }
}

class MembersPane extends StatelessWidget {
  const MembersPane(this.store, {super.key});
  final Store store;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final list = store.users.values.toList()..sort((a, b) => (store.online.contains(b.id) ? 1 : 0) - (store.online.contains(a.id) ? 1 : 0));
        final on = list.where((u) => store.online.contains(u.id)).length;
        return Container(
          color: n.side,
          child: ListView(padding: const EdgeInsets.all(12), children: [
            Text('$on/${list.length} đang trực tuyến', style: TextStyle(color: n.mut, fontSize: 12, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            for (final u in list)
              Opacity(
                opacity: store.online.contains(u.id) ? 1 : .5,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(children: [
                    Avatar(store, u, size: 30, online: store.online.contains(u.id)),
                    const SizedBox(width: 10),
                    Expanded(child: Text(u.name, overflow: TextOverflow.ellipsis)),
                  ]),
                ),
              ),
          ]),
        );
      },
    );
  }
}
