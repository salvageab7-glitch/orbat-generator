import 'package:flutter_test/flutter_test.dart';
import 'package:orbat_core/core/self_check.dart';

void main() {
  test('self-check progress is a determinate fraction', () {
    const progress = SelfCheckProgress(
      completed: 3,
      total: 10,
      label: 'checking',
    );
    expect(progress.value, closeTo(3 / 10, 1e-9));

    const empty = SelfCheckProgress(completed: 0, total: 0, label: '');
    expect(empty.value, 0);

    const full = SelfCheckProgress(completed: 10, total: 10, label: '');
    expect(full.value, 1);
  });
}
