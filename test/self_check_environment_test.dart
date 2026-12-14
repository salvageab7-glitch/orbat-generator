import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbat_core/core/self_check.dart';
import 'package:orbat_core/i18n/l10n.dart';

void main() {
  setUpAll(() => L10n.apply('zh'));

  test('运行环境：可写目录通过', () {
    final temp = Directory.systemTemp.createTempSync('orbat-env-ok-');
    addTearDown(() => temp.deleteSync(recursive: true));

    final item = SelfCheck.checkRuntimeEnvironment(
      appDataPath: temp.path,
      tempPath: temp.path,
      exeDir: r'C:\Tools\Orbat',
    );

    expect(item.ok, isTrue);
    expect(item.level, 'ok');
    expect(item.detail, contains('可写'));
  });

  test('运行环境：不可写目录给出 icacls 修复命令', () {
    final temp = Directory.systemTemp.createTempSync('orbat-env-bad-');
    addTearDown(() => temp.deleteSync(recursive: true));
    // 用一个“文件”充当配置目录：createSync 必然失败，模拟被 ACL/沙箱拒绝。
    final blocked = File('${temp.path}${Platform.pathSeparator}blocked');
    blocked.writeAsStringSync('not a directory');

    final item = SelfCheck.checkRuntimeEnvironment(
      appDataPath: blocked.path,
      tempPath: temp.path,
      exeDir: r'C:\Tools\Orbat',
    );

    expect(item.ok, isFalse);
    expect(item.level, 'fail');
    expect(item.detail, contains('配置目录'));
    expect(item.detail, contains('不可写'));
    expect(item.fix, contains('icacls'));
    expect(item.fix, contains(r'C:\Tools\Orbat'));
  });

  test('运行环境：安卓端不检查 Windows 目录', () {
    final item = SelfCheck.checkRuntimeEnvironment(isAndroid: true);
    expect(item.ok, isTrue);
    expect(item.detail, contains('安卓'));
  });
}
