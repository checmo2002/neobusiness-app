import 'package:flutter_test/flutter_test.dart';
import 'package:neobusiness/store.dart';
import 'package:neobusiness/ui/admin.dart';
import 'package:neobusiness/ui/common.dart';
import 'package:neobusiness/ui/tasks.dart';

void main() {
  test('ngày giờ chung dd/MM HH:mm, khác năm thì thêm năm', () {
    final y = DateTime.now().year;
    expect(fmtWhen(DateTime(y, 12, 5, 7, 3)), '05/12 07:03');
    expect(fmtWhen(DateTime(y - 1, 4, 12, 22, 36)), '12/04/${y - 1} 22:36');
    expect(dayMonth(DateTime(y, 1, 9)), '09/01');
  });

  test('nhật ký: mã việc và mã chức vụ thành chữ', () {
    expect(auditActions['request-approve'], 'Duyệt đơn');
    expect(auditActions['login-qr'], 'Đăng nhập bằng QR');
    expect(auditDetail('a@b.vn thanh_vien_bld quản trị'), 'a@b.vn Thành viên Ban lãnh đạo quản trị');
    expect(auditDetail('truong_phong'), 'Trưởng phòng');
    expect(auditDetail('ma_la'), 'ma_la');
  });

  test('điểm thưởng theo mức duyệt', () {
    Task t(String r, int p) => Task({'id': 1, 'points': p, 'rating': r, 'status': 'done'});
    expect(scoreBreakdown(t('excellent', 10)), '10 điểm + thưởng Xuất sắc 5');
    expect(scoreBreakdown(t('good', 10)), '10 điểm + thưởng Tốt 2');
    expect(scoreBreakdown(t('ok', 10)), 'mức Đạt');
  });
}
