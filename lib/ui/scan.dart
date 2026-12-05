import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'icons.dart';

/// Chỉ điện thoại có camera quét mã; máy tính dán link như cũ.
bool get canScanQr => Platform.isAndroid || Platform.isIOS;

/// Ô dán link trong hộp thoại; điện thoại thêm nút "Quét mã" bên cạnh: quét được thì đóng hộp thoại với nội dung mã.
Widget linkField(BuildContext dialog, TextEditingController c, InputDecoration decoration) {
  final field = TextField(controller: c, autofocus: !canScanQr, decoration: decoration, onSubmitted: (x) => Navigator.pop(dialog, x));
  if (!canScanQr) return field;
  return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
    Expanded(child: field),
    const SizedBox(width: 8),
    OutlinedButton.icon(
      onPressed: () async {
        final v = await Navigator.of(dialog).push<String>(MaterialPageRoute(builder: (_) => const ScanPage()));
        if (v != null && dialog.mounted) Navigator.pop(dialog, v);
      },
      icon: const NeoIcon('qr', size: 18),
      label: const Text('Quét mã'),
    ),
  ]);
}

/// Màn quét mã QR bằng camera sau; trả về nội dung mã đầu tiên đọc được.
class ScanPage extends StatefulWidget {
  const ScanPage({super.key});
  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  bool _done = false;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: const Text('Quét mã QR')),
    body: Stack(fit: StackFit.expand, children: [
      MobileScanner(
        onDetect: (cap) {
          final v = cap.barcodes.map((b) => b.rawValue).whereType<String>().firstOrNull;
          if (v == null || _done) return;
          _done = true;
          Navigator.pop(context, v);
        },
        errorBuilder: (context, e) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              e.errorCode == MobileScannerErrorCode.permissionDenied ? 'App chưa được phép dùng camera. Mở Cài đặt của máy để cho phép, hoặc dán link thay vì quét.' : 'Không mở được camera: ${e.errorDetails?.message ?? e.errorCode.name}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white),
            ),
          ),
        ),
      ),
      const Positioned(
        left: 24,
        right: 24,
        bottom: 40,
        child: Text('Đưa mã QR vào giữa khung hình', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
      ),
    ]),
  );
}
