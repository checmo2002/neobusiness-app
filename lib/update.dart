import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'theme.dart';
import 'ui/daily_kit.dart' show Btn;
import 'ui/icons.dart';

/// Tự cập nhật app. Đọc `latest.json` của bản phát hành mới nhất (không tính pre-release) trên GitHub
/// (CI tạo khi đẩy tag `v*`, xem .github/workflows/build.yml):
///   {"version": "2.0.1", "notes": "...", "page": "(trang bản phát hành)",
///    "windows": {"url", "sha256", "size"}, "android": {...}, "macos": {...}}
/// Windows: tải bộ cài, kiểm SHA-256, bấm "Cập nhật" thì chạy im lặng rồi thoát (bộ cài tự mở lại app).
/// Android: mở link APK, Android tự cài đè (chỉ được khi cùng khoá ký). Không tự cài trong app để
/// không cần quyền REQUEST_INSTALL_PACKAGES và hợp chính sách Google Play (cấm app tự cập nhật ngoài Play).
/// macOS / Linux: mở link tải. iPhone: cập nhật qua App Store / TestFlight, không hiện gì.
class Updater extends ChangeNotifier {
  Updater({this.manifest = 'https://github.com/checmo2002/neobusiness-app/releases/latest/download/latest.json'});
  final String manifest;

  String? current; // bản đang chạy (dòng version: trong pubspec.yaml)
  String? version; // bản mới, null = chưa có / đã bấm "Để sau"
  String? notes;
  bool applying = false;
  Uri? _link; // Android / macOS / Linux: link tải
  File? _installer; // Windows: bộ cài đã tải và kiểm SHA-256
  String? _later;
  Timer? _timer;

  void start() {
    // không kiểm tra khi chạy flutter test (hẹn giờ 6 giờ làm hỏng bài thử giao diện)
    if (_timer != null || Platform.isIOS || Platform.environment.containsKey('FLUTTER_TEST')) return;
    check();
    _timer = Timer.periodic(const Duration(hours: 6), (_) => check());
  }

  Future<void> check() async {
    try {
      current ??= (await PackageInfo.fromPlatform()).version;
      final r = await http.get(Uri.parse(manifest)).timeout(const Duration(seconds: 30));
      if (r.statusCode != 200) return; // chưa có bản phát hành nào
      final m = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      final v = m['version'] as String;
      if (!isNewer(v, current!) || v == version || v == _later) return;
      final asset = m[Platform.operatingSystem] as Map<String, dynamic>?;
      if (Platform.isWindows) {
        if (asset == null) return;
        _installer = await _download(Uri.parse(asset['url'] as String), asset['sha256'] as String, v);
      } else {
        _link = Uri.parse((asset?['url'] ?? m['page']) as String);
      }
      version = v;
      notes = m['notes'] as String?;
      notifyListeners();
    } catch (e) {
      debugPrint('update: $e'); // mất mạng, GitHub lỗi… lần sau kiểm tra lại
    }
  }

  Future<File> _download(Uri url, String sha, String v) async {
    final r = await http.get(url).timeout(const Duration(minutes: 10));
    if (r.statusCode != 200) throw 'tải bộ cài: HTTP ${r.statusCode}';
    if (sha256.convert(r.bodyBytes).toString() != sha.toLowerCase()) throw 'bộ cài sai SHA-256';
    final f = File('${Directory.systemTemp.path}${Platform.pathSeparator}NeoBusiness-Setup-$v.exe');
    await f.writeAsBytes(r.bodyBytes, flush: true);
    return f;
  }

  Future<void> apply() async {
    if (_installer != null) {
      applying = true;
      notifyListeners();
      await Process.start(_installer!.path, ['/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CLOSEAPPLICATIONS'], mode: ProcessStartMode.detached);
      exit(0);
    }
    if (_link != null) await launchUrl(_link!, mode: LaunchMode.externalApplication);
  }

  void later() {
    _later = version;
    version = null;
    notifyListeners();
  }
}

/// `a` mới hơn `b`? So từng số của x.y.z (bỏ phần +build, -pre).
bool isNewer(String a, String b) {
  List<int> p(String s) => s.split(RegExp(r'[+-]')).first.split('.').map((x) => int.tryParse(x) ?? 0).toList();
  final x = p(a), y = p(b);
  for (var i = 0; i < 3; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d > 0;
  }
  return false;
}

final updater = Updater();

/// Thẻ "Đã có bản mới" nổi ở trên cùng, giống `.vnote` của web. Đặt bọc ngoài cả app:
///   MaterialApp(builder: (context, child) => UpdateBanner(child: child!), …)
class UpdateBanner extends StatefulWidget {
  const UpdateBanner({super.key, required this.child});
  final Widget child;
  @override
  State<UpdateBanner> createState() => _UpdateBannerState();
}

class _UpdateBannerState extends State<UpdateBanner> {
  @override
  void initState() {
    super.initState();
    updater.start();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: updater,
    builder: (context, _) {
      final n = context.neo;
      final v = updater.version;
      final hint = updater.applying
          ? 'Đang cập nhật, app tự mở lại sau vài giây…'
          : Platform.isWindows
          ? 'App tự đóng và mở lại sau vài giây. Gửi nốt tin đang soạn dở trước khi bấm.'
          : Platform.isAndroid
          ? 'Tải bản cài rồi mở để cài đè, dữ liệu vẫn giữ nguyên.'
          : 'Tải bản mới rồi cài đè lên bản đang dùng.';
      final phone = MediaQuery.sizeOf(context).width <= 560;
      // Dải mỏng phía trên, đẩy nội dung xuống (không đè lên nút Đăng xuất / Máy chủ như thẻ nổi cũ)
      // cấu trúc luôn giữ nguyên (con có khoá) để Navigator bên trong không bị dựng lại khi dải hiện / ẩn
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (v != null)
            Material(
              color: n.card,
              child: SafeArea(
                bottom: false,
                child: Container(
                  padding: EdgeInsets.fromLTRB(phone ? 12 : 16, 6, phone ? 8 : 12, 6),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: n.line)),
                  ),
                  child: Row(
                    spacing: phone ? 8 : 12,
                    children: [
                      NeoIcon('download', size: 18, color: n.acc),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Đã có bản mới $v',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontWeight: FontWeight.w700, color: n.tx, fontSize: 14, height: 1.3),
                            ),
                            Text(
                              hint,
                              maxLines: phone ? 1 : 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: n.mut, height: 1.3),
                            ),
                          ],
                        ),
                      ),
                      Btn.primary(Platform.isWindows ? 'Cập nhật' : 'Tải về', small: true, onTap: updater.applying ? null : updater.apply),
                      if (!updater.applying) Btn('Để sau', small: true, onTap: updater.later),
                    ],
                  ),
                ),
              ),
            ),
          Expanded(
            key: const ValueKey('app'),
            child: MediaQuery.removePadding(context: context, removeTop: v != null, child: widget.child),
          ),
        ],
      );
    },
  );
}
