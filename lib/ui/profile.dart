import 'package:material_ui/material_ui.dart';

import '../store.dart';
import '../theme.dart';
import 'common.dart';

/// Thẻ hồ sơ một người: ảnh bìa, ảnh đại diện, chức vụ, phòng ban, giới thiệu, nút nhắn riêng.
Future<void> showProfile(BuildContext context, Store s, int userId) => showDialog(context: context, builder: (_) => _ProfileCard(s, userId));

class _ProfileCard extends StatelessWidget {
  const _ProfileCard(this.s, this.userId);
  final Store s;
  final int userId;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final u = s.userById(userId);
    final dept = s.departments.where((d) => d['id'] == u.deptId).firstOrNull?['name'] as String?;
    final banner = u.j['banner'] as String?;
    final about = (u.j['about'] ?? '') as String;
    final on = s.online.contains(u.id);
    return Dialog(
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            height: 96,
            child: banner != null ? Image.network(s.api.abs(banner), headers: s.api.authHeaders, fit: BoxFit.cover, errorBuilder: (_, _, _) => ColoredBox(color: n.acc)) : ColoredBox(color: n.acc.withValues(alpha: .8)),
          ),
          Transform.translate(
            offset: const Offset(0, -36),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: n.card, width: 5)), child: Avatar(s, u, size: 72, online: on)),
                const SizedBox(height: 8),
                Text(u.name, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text([positions[u.position] ?? '', ?dept, if (u.j['isAdmin'] == true) 'Quản trị'].where((x) => x.isNotEmpty).join(' · '), style: TextStyle(color: n.mut)),
                Text(on ? 'Đang trực tuyến' : 'Ngoại tuyến', style: TextStyle(color: on ? n.good : n.faint, fontSize: 12)),
                if (about.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text('Giới thiệu', style: TextStyle(color: n.mut, fontSize: 12, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  SelectableText(about, style: const TextStyle(height: 1.4)),
                ],
                if (u.id != s.myId && !u.bot) ...[
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () async {
                      Navigator.pop(context);
                      s.go('chat');
                      await s.openDmWith(u.id);
                    },
                    icon: const Icon(Icons.chat_bubble_outline),
                    label: const Text('Nhắn riêng'),
                  ),
                ],
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
